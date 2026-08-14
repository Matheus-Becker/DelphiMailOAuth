unit uEmailReaderService;

interface

uses
  SysUtils, Classes, NetEncoding, DateUtils, TypInfo, Rtti, JSON, IOUtils, IdGlobal, IdURI, RegularExpressions,
  IdHTTP, IdSSLOpenSSL, IdIMAP4, IdPOP3, IdMessage, IdMessageCollection, IdExplicitTLSClientServerBase,
  uOAuthTypes, uOAuthService, uEmailTypes, uEmailService, Generics.Collections, IdAttachment, IdText,

  Net.HttpClient, Net.URLClient, NetConsts, IdSASLUserPass,
  Net.HttpClientComponent, IdSASL, IdSASLCollection, IdSASLPlain, IdSASLLogin, IdSASLOAuth, IdUserPassProvider;

type
  TEmailReadMethod = (ermGraphAPI, ermIMAP, ermPOP3);

  TEmailReaderService = class
  private
    FOAuthService: TOAuthService;
    FCurrentToken: TOAuthToken;
    FOnLog: TEmailLogEvent;
    FOnProgress: TEmailReadProgress;
    
    procedure InternalLog(const ALog: string);
    function HttpGet(const AURL: string; const AToken: string): string;
    
    // Graph API
    function ReadViaGraphAPI(const AConfig: TEmailConfig; AFolder: TEmailFolder;
      AMaxCount: Integer; sOverride: String = ''): TEmailList;
    function ParseGraphMessage(const AJson: TJSONObject): TEmailMessage;

    // IMAP4
    function ReadViaIMAP(const AConfig: TEmailConfig; AFolder: TEmailFolder;
      AMaxCount: Integer; sOverride: String = ''): TEmailList;
    procedure ConfigureAuthIMAP(AIMAP: TIdIMAP4; AUserPass: TIdUserPassProvider; AConfig: TEmailConfig);

    // POP3
    function ReadViaPOP3(const AConfig: TEmailConfig; AMaxCount: Integer): TEmailList;
    procedure ConfigureAuthPOP3(APOP3: TIdPOP3; AUserPass: TIdUserPassProvider; AConfig: TEmailConfig);

  public
    constructor Create;
    destructor Destroy; override;

    property OnLog: TEmailLogEvent read FOnLog write FOnLog;
    property OnProgress: TEmailReadProgress read FOnProgress write FOnProgress;

    function Authenticate(const AConfig: TEmailConfig): Boolean;
    function ReadEmails(const AConfig: TEmailConfig;
      AFolder: TEmailFolder = efInbox; AMaxCount: Integer = 50; AMethod: TEmailReadMethod = ermGraphAPI; sOverride: String = ''): TEmailList;

    function GetMailBoxes(const AConfig: TEmailConfig): TStringList;
    function GetMailboxesGraph(const AConfig: TEmailConfig): TStringList;
    function MarkAsRead(const AConfig: TEmailConfig; const AMessageId: string): Boolean;
    function DeleteEmail(const AConfig: TEmailConfig; const AMessageId: string): Boolean;

    function GenerateBoundary: string;
    function EncodeBase64Folded(const ABytes: TBytes): string;
    function BuildEmlContent(const AEmail: TEmailMessage; const AIsReply: Boolean = False): string;
    function EncodeEmailHeader(const AText: string): string;

  end;

  function ComponentToJSONObject(AObj: TObject): TJSONObject;
  function FixIndyCharset(const AText: string; const ACharSet: string): string;
  function SanitizeEmailHTML(const AHTML: string): string;

implementation

function ComponentToJSONObject(AObj: TObject): TJSONObject;

  // Função auxiliar interna para gerenciar a recursão e a lista de objetos visitados
  function InternalToJSON(Obj: TObject; VisitedList: TList<TObject>): TJSONValue;
  var
    Context: TRttiContext;
    RttiType: TRttiType;
    Prop: TRttiProperty;
    Val: TValue;
    ChildObj: TObject;
    ChildArray: TJSONArray;
    Collection: TCollection;
    Item: TCollectionItem;
    I: Integer;
  begin
    if not Assigned(Obj) then
      Exit(TJSONNull.Create);

    // Evita loop infinito por referência circular (ex: Owner / Parent)
    if VisitedList.Contains(Obj) then
      Exit(TJSONString.Create('<Circular Reference>'));

    // Registra o objeto atual na lista de visitados
    VisitedList.Add(Obj);
    try
      // Se for uma TCollection (ex: Items de um ListView, colunas, etc.)
      if Obj is TCollection then
      begin
        ChildArray := TJSONArray.Create;
        Collection := TCollection(Obj);
        for I := 0 to Collection.Count - 1 do
        begin
          Item := Collection.Items[I];
          ChildArray.AddElement(InternalToJSON(Item, VisitedList));
        end;
        Exit(ChildArray);
      end;

      // Cria o objeto JSON padrão para instâncias normais
      Result := TJSONObject.Create;
      Context := TRttiContext.Create;
      RttiType := Context.GetType(Obj.ClassType);

      for Prop in RttiType.GetProperties do
      begin
        if not Prop.IsReadable then Continue;

        try
          Val := Prop.GetValue(Obj);

          // 1. Tipos primitivos e simples
          if Prop.PropertyType.TypeKind in [tkInteger, tkChar, tkEnumeration, tkFloat, tkString, tkUString, tkWChar, tkLString, tkInt64] then
          begin
            TJSONObject(Result).AddPair(Prop.Name.Trim, Val.ToString.Trim);
          end

          // 2. Objetos aninhados ou Coleções
          else if Prop.PropertyType.TypeKind = tkClass then
          begin
            if not Val.IsEmpty and (Val.AsObject <> nil) then
            begin
              ChildObj := Val.AsObject;
              // Chama recursivamente e adiciona fazendo o cast correto para TJSONObject
              TJSONObject(Result).AddPair(Prop.Name.Trim, InternalToJSON(ChildObj, VisitedList));
            end
            else
            begin
              TJSONObject(Result).AddPair(Prop.Name.Trim, TJSONNull.Create);
            end;
          end;

        except
          // Ignora propriedades que geram exceção na leitura
        end;
      end;

    finally
      // Remove o objeto da lista ao sair do escopo para permitir instâncias iguais em galhos diferentes
      VisitedList.Remove(Obj);
    end;
  end;

var
  Visited: TList<TObject>;
begin
  Visited := TList<TObject>.Create;
  try
    Result := InternalToJSON(AObj, Visited) as TJSONObject;
    if not Assigned(Result) then
      Result := TJSONObject.Create; // Garante retorno válido caso a raiz seja nula
  finally
    Visited.Free;
  end;
end;

// Helper para garantir que o texto do Indy esteja em UTF-8 correto no Delphi
function FixIndyCharset(const AText: string; const ACharSet: string): string;
var
  LEncoding: TEncoding;
begin
  if ACharSet.ToLower.Contains('iso-8859-1') or ACharSet.ToLower.Contains('windows-1252') then
  begin
    LEncoding := TEncoding.GetEncoding(1252); // Windows ANSI
    try
      // Converte os bytes da string atual para o encoding correto e depois para UTF-8
      try Result := TEncoding.UTF8.GetString(TEncoding.Default.GetBytes(AText)); except Result := AText; end;
    finally
      LEncoding.Free;
    end;
  end
  else
    Result := AText; // Já é UTF-8
end;

//Helper para Bloqueio de Tracking Pixels (Remote Images) Spammers e ferramentas de marketing usam imagens de 1x1 pixel hospedadas em servidores externos para saber se, quando e onde (IP) você abriu o e-mail.
function SanitizeEmailHTML(const AHTML: string): string;
begin
  //Result := AHTML;
  // Substitui tags <img> que apontam para http/https por um ícone de "bloqueado"
  // Isso evita que o TEdgeBrowser faça requisições GET automáticas para servidores de tracking.
  Result := TRegEx.Replace(AHTML, '<img([^>]*)src=["''](https?://[^"'']+)["'']',
    '<img$1src="local_blocked_image.png" data-original-src="$2"', [TRegExOption.roIgnoreCase]);
end;

{ TEmailReaderService }

constructor TEmailReaderService.Create;
begin
  inherited Create;
  FOAuthService := TOAuthService.Create;
  FOAuthService.OnLog := procedure(const ALog: string)
  begin
    InternalLog('[OAuth] ' + ALog.Trim);
  end;
end;

destructor TEmailReaderService.Destroy;
begin
  FreeAndNil(FOAuthService);
  inherited;
end;

procedure TEmailReaderService.InternalLog(const ALog: string);
begin
  if Assigned(FOnLog) then
    FOnLog(ALog.Trim);
end;

function TEmailReaderService.Authenticate(const AConfig: TEmailConfig): Boolean;
begin
  Result := False;
  InternalLog('Iniciando autenticação para leitura...');
  
  case AConfig.OAuthMethod of
    omAuthCode: FCurrentToken := FOAuthService.AuthCodeFlow(AConfig.OAuthConfig);
    omAuthCodePKCE: FCurrentToken := FOAuthService.AuthCodePKCEFlow(AConfig.OAuthConfig);
    omDeviceCode: FCurrentToken := FOAuthService.DeviceCodeFlow(AConfig.OAuthConfig);
    omImplicit: FCurrentToken := FOAuthService.ImplicitFlow(AConfig.OAuthConfig);
    omROPC: FCurrentToken := FOAuthService.ROPCFlow(AConfig.OAuthConfig);
    omClientCredentials: FCurrentToken := FOAuthService.ClientCredentialsFlow(AConfig.OAuthConfig);
    omRefreshToken: FCurrentToken := FOAuthService.RefreshTokenFlow(AConfig.OAuthConfig, '');
  end;
  
  Result := FCurrentToken.AccessToken.Trim <> '';
  if Result then
    InternalLog('Token obtido com sucesso!')
  else
    InternalLog('ERRO: Falha ao obter token.');
end;

function TEmailReaderService.ReadEmails(const AConfig: TEmailConfig;
  AFolder: TEmailFolder; AMaxCount: Integer; AMethod: TEmailReadMethod; sOverride: String): TEmailList;
begin
  InternalLog('Iniciando leitura de e-mails via ' + GetEnumName(TypeInfo(TEmailReadMethod), Integer(AMethod)));

  case AMethod of
    ermGraphAPI: Result := ReadViaGraphAPI(AConfig, AFolder, AMaxCount, sOverride.Trim);
    ermIMAP: Result := ReadViaIMAP(AConfig, AFolder, AMaxCount, sOverride.Trim);
    ermPOP3: Result := ReadViaPOP3(AConfig, AMaxCount); // POP3 ignora pasta
  end;

  InternalLog(Format('%d e-mails carregados.', [Length(Result)]));
end;

{function TEmailReaderService.ReadEmails(const AConfig: TEmailConfig;
  AFolder: TEmailFolder; AMaxCount: Integer; AMethod: TEmailReadMethod): TEmailList;
begin
  InternalLog('Iniciando leitura de e-mails...');
  
  // Graph API para Office 365, IMAP para outros servidores
  if AConfig.OAuthMethod <> omTraditional then
    Result := ReadViaGraphAPI(AConfig, AFolder, AMaxCount)
  else
    Result := ReadViaIMAP(AConfig, AFolder, AMaxCount);
    
  InternalLog(Format('%d e-mails carregados.', [Length(Result)]));
end;}

// ============================================================================
// GRAPH API
// ============================================================================

function TEmailReaderService.HttpGet(const AURL: string; const AToken: string): string; //NÃO USAR GET'S DO INDY ELES NÃO FUNCIONAM!!
var
  LHTTP: THTTPClient;
  LResponse: IHTTPResponse;
  LHeaders: TArray<TNetHeader>;
  LStatusCode: Integer;
  CurlCommand, LogPath, LogContent: String;
  LogJSON: TJSONOBject;
begin
  Result := '';
  LHTTP := THTTPClient.Create;
  try
    // Configurar headers (semelhante ao Postman)
    SetLength(LHeaders, 3);
    LHeaders[0] := TNetHeader.Create('Authorization', 'Bearer ' + AToken.Trim);
    LHeaders[1] := TNetHeader.Create('Accept', 'application/json');
    LHeaders[2] := TNetHeader.Create('Content-Type', 'application/x-www-form-urlencoded');

    // User-Agent padrão (WinHTTP usa um próprio, mas podemos sobrescrever)
    LHTTP.UserAgent := 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)';

    CurlCommand := Format('curl "%s"', [AURL.Trim]);
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Content-Type: application/x-www-form-urlencoded"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Accept: application/json"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "UserAgent: Mozilla/5.0 (Windows NT 10.0; Win64; x64)"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Authorization: Bearer '+AToken.Trim+'"';

    LogContent := '=== REQUEST (cURL) ===' + sLineBreak +
                  CurlCommand.Trim;

    LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'oauth_curl_get_log.txt').Trim;
    TFile.WriteAllText(LogPath.Trim, LogContent.Trim, TEncoding.UTF8);

    // Timeout (em ms)
    //LHTTP.ConnectionTimeout := 30000;
    //LHTTP.ResponseTimeout := 60000;

    // Aceitar redirecionamentos (padrão do WinHTTP)
    LHTTP.AllowCookies := True;
    LHTTP.HandleRedirects := True;

    LogJSON := ComponentToJSONObject(LHTTP);
    LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'LHTTPGET_JSON.json').Trim;
    TFile.WriteAllText(LogPath.Trim, LogJSON.ToJSON.Trim, TEncoding.UTF8);

    InternalLog('GET ' + AURL.Trim);

    // A mágica: WinHTTP lida com a codificação de URL EXATAMENTE como o navegador/Postman
    LResponse := LHTTP.Get(AURL.Trim, nil, LHeaders);
    LStatusCode := LResponse.StatusCode;

    InternalLog(Format('HTTP Response: %d %s', [LStatusCode, LResponse.StatusText.Trim]));

    if LStatusCode >= 400 then
    begin
      Result := LResponse.ContentAsString(TEncoding.UTF8).Trim;
      InternalLog('Response Body: ' + Result.Trim);
      raise Exception.CreateFmt('HTTP Error %d: %s - %s',
        [LStatusCode, LResponse.StatusText.Trim, Result]);
    end;

    Result := LResponse.ContentAsString(TEncoding.UTF8).Trim;

    LogContent := '=== REQUEST (cURL) ===' + sLineBreak +
                  CurlCommand.Trim + sLineBreak + sLineBreak +
                  '=== RESPONSE ===' + sLineBreak +
                  Result.Trim;

    LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'oauth_curl_get_log.txt').Trim;
    TFile.WriteAllText(LogPath.Trim, LogContent.Trim, TEncoding.UTF8);

    // Log opcional
    //LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'graph_response.json');
    //TFile.WriteAllText(LogPath.Trim, Result.Trim, TEncoding.UTF8);

  finally
    LHTTP.Free;
  end;
end;

{function TEmailReaderService.HttpGet(const AURL: string; const AToken: string): string;
var
  LHTTP: TIdHTTP;
  LSSL: TIdSSLIOHandlerSocketOpenSSL;
  LResponse: TStringStream;
  //LogJSON: TJSONOBject;
  LogPath, CurlCommand, LogContent, LDecodedURL: string;
begin
  LHTTP := TIdHTTP.Create(nil);
  LSSL := TIdSSLIOHandlerSocketOpenSSL.Create(LHTTP);
  LResponse := TStringStream.Create('', TEncoding.UTF8);
  try
    LSSL.SSLOptions.SSLVersions := [sslvTLSv1_2];
    LSSL.SSLOptions.Mode := sslmClient;
    LHTTP.IOHandler := LSSL;
    LHTTP.HandleRedirects := True;
    LHTTP.Request.UserAgent := 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)';
    LHTTP.Request.CustomHeaders.AddValue('Authorization', 'Bearer ' + AToken.Trim);
    LHTTP.Request.Accept := 'application/json';

    CurlCommand := Format('curl "%s"', [AURL.Trim]);
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Content-Type: application/x-www-form-urlencoded"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Accept: application/json"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "UserAgent: Mozilla/5.0 (Windows NT 10.0; Win64; x64)"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Authorization: Bearer '+AToken.Trim+'"';

    //LogJSON := ComponentToJSONObject(LHTTP);
    //LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'LHTTPGET_JSON.json').Trim;
    //TFile.WriteAllText(LogPath.Trim, LogJSON.ToJSON.Trim, TEncoding.UTF8);

    LogContent := '=== REQUEST (cURL) ===' + sLineBreak +
                  CurlCommand.Trim;

    LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'oauth_curl_get_log.txt').Trim;
    TFile.WriteAllText(LogPath.Trim, LogContent.Trim, TEncoding.UTF8);

    // Decodificar a URL antes de enviar
    // Isso reverte qualquer codificação automática que o Indy faria
    //LDecodedURL := TIdURI.URLDecode(AURL, IndyTextEncoding_UTF8);

    // Mas cuidado: isso pode codificar de novo. Melhor abordagem:
    // Construir a URL sem usar métodos que codificam
    //LHTTP.Get(LDecodedURL.Trim, LResponse); // Passar a URL original, não codificada

    LHTTP.Get(AUrl.Trim, LResponse);

    LogContent := '=== REQUEST (cURL) ===' + sLineBreak +
                  CurlCommand.Trim + sLineBreak + sLineBreak +
                  '=== RESPONSE ===' + sLineBreak +
                  LResponse.DataString.Trim;

    LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'oauth_curl_get_log.txt').Trim;
    TFile.WriteAllText(LogPath.Trim, LogContent.Trim, TEncoding.UTF8);

    Result := LResponse.DataString.Trim;
  finally
    LResponse.Free;
    LHTTP.Free;
  end;
end;}

function TEmailReaderService.ReadViaGraphAPI(const AConfig: TEmailConfig; 
  AFolder: TEmailFolder; AMaxCount: Integer; sOverride: String): TEmailList;
var
  LEndpoint, LResponse, LFolderName, LogPath: string;
  LJson, LValue: TJSONValue;
  LMessages: TJSONArray;
  I: Integer;
  LMessage: TJSONObject;
begin
  SetLength(Result, 0);
  
  // Define a pasta
  case AFolder of
    efInbox: LFolderName := 'INBOX';
    efSent: LFolderName := 'sentitems';
    efDrafts: LFolderName := 'drafts';
    efTrash: LFolderName := 'deleteditems';
    efArchive: LFolderName := 'archive';
    efOutbox: LFolderName := 'outbox';
    efSpam: LFolderName := 'spam';
    efJunk: LFolderName := 'junk';
  else
    LFolderName := 'INBOX';
  end;

  if sOverride.Trim <> '' then
    LFolderName := sOverride.Trim; //Me permite pegar qualquer mailbox de qualquer provedor que eu quiser
  
  // Endpoint: /me/messages para delegado, /users/{email}/messages para app-only
  if AConfig.OAuthMethod = omClientCredentials then
    LEndpoint := Format('https://graph.microsoft.com/v1.0/users/%s/mailFolders/%s/messages?$top=%d&$orderby=receivedDateTime desc&$expand=attachments',
      [AConfig.FromEmail.Trim, LFolderName.Trim, AMaxCount])
  else
    LEndpoint := Format('https://graph.microsoft.com/v1.0/me/mailFolders/%s/messages?$top=%d&$orderby=receivedDateTime desc&$expand=attachments',
      [LFolderName.Trim, AMaxCount]);
  
  InternalLog('GET ' + LEndpoint.Trim);
  
  LResponse := HttpGet(LEndpoint.Trim, FCurrentToken.AccessToken.Trim);

  LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'GRAPH_API_READ.json').Trim;
  TFile.WriteAllText(LogPath.Trim, LResponse.Trim, TEncoding.UTF8);

  LJson := TJSONObject.ParseJSONValue(LResponse.Trim);
  try
    if LJson is TJSONObject then
    begin
      if TJSONObject(LJson).TryGetValue('value', LMessages) then
      begin
        SetLength(Result, LMessages.Count);
        for I := 0 to LMessages.Count - 1 do
        begin
          LMessage := LMessages.Items[I] as TJSONObject;
          Result[I] := ParseGraphMessage(LMessage);
          
          if Assigned(FOnProgress) then
            FOnProgress(I + 1, LMessages.Count, Result[I].Subject);
        end;
      end;
    end;
  finally
    LJson.Free;
  end;
end;

function TEmailReaderService.ParseGraphMessage(const AJson: TJSONObject): TEmailMessage;
var
  LFrom, LSender, LEmailAddress, LBodyObj, LFlagObj: TJSONObject;
  LToRecipients, LCcRecipients, LBccRecipients, LReplyTo, LAttachments: TJSONArray;
  LAttObj: TJSONObject;
  LJsonVal: TJSONValue;
  I: Integer;
  LValue, LContentType, LBase64Content: string;
  LDateTime: TDateTime;
  LAtt: TEmailAttachment;
  LReadReceipt, LDeliveryReceipt: Boolean;
begin
  // Garante que todos os campos iniciem limpos (False, 0, '') evitando lixo de memória
  Result := Default(TEmailMessage);

  // =================================================================
  // IDENTIFICAÇÃO E THREADING
  // =================================================================
  AJson.TryGetValue<string>('id', Result.Id);
  AJson.TryGetValue<string>('internetMessageId', Result.MessageId);
  AJson.TryGetValue<string>('subject', Result.Subject);

  // Nota: O Graph API usa "conversationId" para threading, mas não expõe
  // "In-Reply-To" e "References" nativamente no payload básico (apenas via $select=internetMessageHeaders).

  // =================================================================
  // REMETENTES E DESTINATÁRIOS COMPLETOS
  // =================================================================
  if AJson.TryGetValue<TJSONObject>('from', LFrom) then
  begin
    if LFrom.TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
    begin
      LEmailAddress.TryGetValue<string>('name', Result.FromName);
      LEmailAddress.TryGetValue<string>('address', Result.FromEmail);
    end;
  end;

  if AJson.TryGetValue<TJSONObject>('sender', LSender) then
  begin
    if LSender.TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
      LEmailAddress.TryGetValue<string>('address', Result.SenderEmail);
  end;

  // To
  if AJson.TryGetValue<TJSONArray>('toRecipients', LToRecipients) then
  begin
    SetLength(Result.ToList, LToRecipients.Count);
    for I := 0 to LToRecipients.Count - 1 do
    begin
      if (LToRecipients.Items[I] as TJSONObject).TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
        LEmailAddress.TryGetValue<string>('address', Result.ToList[I]);
    end;
  end;

  // CC
  if AJson.TryGetValue<TJSONArray>('ccRecipients', LCcRecipients) then
  begin
    SetLength(Result.CcList, LCcRecipients.Count);
    for I := 0 to LCcRecipients.Count - 1 do
    begin
      if (LCcRecipients.Items[I] as TJSONObject).TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
        LEmailAddress.TryGetValue<string>('address', Result.CcList[I]);
    end;
  end;

  // BCC
  if AJson.TryGetValue<TJSONArray>('bccRecipients', LBccRecipients) then
  begin
    SetLength(Result.BccList, LBccRecipients.Count);
    for I := 0 to LBccRecipients.Count - 1 do
    begin
      if (LBccRecipients.Items[I] as TJSONObject).TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
        LEmailAddress.TryGetValue<string>('address', Result.BccList[I]);
    end;
  end;

  // ReplyTo
  if AJson.TryGetValue<TJSONArray>('replyTo', LReplyTo) then
  begin
    SetLength(Result.ReplyToList, LReplyTo.Count);
    for I := 0 to LReplyTo.Count - 1 do
    begin
      if (LReplyTo.Items[I] as TJSONObject).TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
        LEmailAddress.TryGetValue<string>('address', Result.ReplyToList[I]);
    end;
  end;

  // =================================================================
  // DATAS E PRIORIDADE
  // =================================================================
  if AJson.TryGetValue<string>('receivedDateTime', LValue) then
    if TryISO8601ToDate(LValue.Trim, LDateTime) then
      Result.ReceivedAt := LDateTime;

  if AJson.TryGetValue<string>('sentDateTime', LValue) then
    if TryISO8601ToDate(LValue.Trim, LDateTime) then
      Result.SentAt := LDateTime;

  // Importance (Priority)
  if AJson.TryGetValue<string>('importance', LValue) then
  begin
    LValue := LValue.ToLower;
    if LValue = 'high' then
      Result.Priority := epHigh
    else if LValue = 'low' then
      Result.Priority := epLow
    else
      Result.Priority := epNormal;
  end;

  // =================================================================
  // FLAGS (Status)
  // =================================================================
  AJson.TryGetValue<Boolean>('isRead', Result.IsRead);
  AJson.TryGetValue<Boolean>('isDraft', Result.IsDraft);

  // Flag Status ('notFlagged', 'flagged', 'complete')
  if AJson.TryGetValue<TJSONObject>('flag', LFlagObj) then
  begin
    if LFlagObj.TryGetValue<string>('flagStatus', LValue) then
      Result.IsFlagged := (LValue.ToLower.Trim = 'flagged') or (LValue.ToLower.Trim = 'complete');
  end;

  // Is Answered - O Graph não retorna um booleano "isAnswered" nativo no objeto message básico.
  Result.IsAnswered := False;

  // =================================================================
  // CORPO E METADADOS
  // =================================================================
  if AJson.TryGetValue<TJSONObject>('body', LBodyObj) then
  begin
    LBodyObj.TryGetValue<string>('contentType', LContentType);
    if LBodyObj.TryGetValue<string>('content', LValue) then
    begin
      if SameText(LContentType, 'html') then
        Result.BodyHTML := LValue.Trim
      else
        Result.BodyText := LValue.Trim;
    end;
  end;

  Result.CharSet := 'utf-8'; // O Graph API normaliza o response do JSON para UTF-8

  // Recibos de Leitura e Entrega
  if AJson.TryGetValue<Boolean>('isReadReceiptRequested', LReadReceipt) and LReadReceipt then
    Result.ReceiptRecipient := 'Read Receipt Requested';

  if AJson.TryGetValue<Boolean>('isDeliveryReceiptRequested', LDeliveryReceipt) and LDeliveryReceipt then
    Result.ReceiptRecipient := 'Delivery Receipt Requested';

  AJson.TryGetValue<Boolean>('hasAttachments', Result.HasAttachments);

  // =================================================================
  // ANEXOS (Decode de Base64 e Metadados)
  // =================================================================
  if AJson.TryGetValue<TJSONArray>('attachments', LAttachments) then
  begin
    SetLength(Result.Attachments, LAttachments.Count);
    for I := 0 to LAttachments.Count - 1 do
    begin
      if not (LAttachments.Items[I] is TJSONObject) then Continue;
      LAttObj := LAttachments.Items[I] as TJSONObject;

      LAtt := Default(TEmailAttachment);

      LAttObj.TryGetValue<string>('name', LValue);
      LAtt.Name := LValue.Trim;
      LAtt.FileName := LValue.Trim;

      LAttObj.TryGetValue<string>('contentType', LAtt.ContentType);
      LAttObj.TryGetValue<Integer>('size', LAtt.Size);
      LAttObj.TryGetValue<Boolean>('isInline', LAtt.IsInline);

      // Tratamento seguro para valores nulos (ex: "contentId": null no JSON)
      if LAttObj.TryGetValue('contentId', LJsonVal) and not (LJsonVal is TJSONNull) then
        LAtt.ContentID := LJsonVal.Value.Trim;

      if LAttObj.TryGetValue('contentLocation', LJsonVal) and not (LJsonVal is TJSONNull) then
        LAtt.ContentLocation := LJsonVal.Value.Trim;

      // Decode Base64 (Apenas para fileAttachment)
      if LAttObj.TryGetValue<string>('@odata.type', LValue) and SameText(LValue.Trim, '#microsoft.graph.fileAttachment') then
      begin
        if LAttObj.TryGetValue<string>('contentBytes', LBase64Content) then
          LAtt.ContentBytes := TNetEncoding.Base64.DecodeStringToBytes(LBase64Content);
      end;

      Result.Attachments[I] := LAtt;
    end;
    // Sobrescreve o HasAttachments baseado na contagem real extraída com sucesso
    Result.HasAttachments := Length(Result.Attachments) > 0;
  end;
end;

{function TEmailReaderService.ParseGraphMessage(const AJson: TJSONObject): TEmailMessage;
var
  LFrom, LEmailAddress: TJSONObject;
  LToRecipients: TJSONArray;
  I: Integer;
  LValue: string;
  LDateTime: TDateTime;
begin
  // ID
  AJson.TryGetValue<string>('id', Result.Id);
  
  // Subject
  AJson.TryGetValue<string>('subject', Result.Subject);
  
  // From
  if AJson.TryGetValue<TJSONObject>('from', LFrom) then
  begin
    if LFrom.TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
    begin
      LEmailAddress.TryGetValue<string>('name', Result.FromName);
      LEmailAddress.TryGetValue<string>('address', Result.FromEmail);
    end;
  end;
  
  // To
  if AJson.TryGetValue<TJSONArray>('toRecipients', LToRecipients) then
  begin
    SetLength(Result.ToList, LToRecipients.Count);
    for I := 0 to LToRecipients.Count - 1 do
    begin
      if (LToRecipients.Items[I] as TJSONObject).TryGetValue<TJSONObject>('emailAddress', LEmailAddress) then
        LEmailAddress.TryGetValue<string>('address', Result.ToList[I]);
    end;
  end;
  
  // Received DateTime
  if AJson.TryGetValue<string>('receivedDateTime', LValue) then
  begin
    // Formato: 2026-02-11T10:26:45Z
    if TryISO8601ToDate(LValue.Trim, LDateTime) then
      Result.ReceivedAt := LDateTime;
  end;

  // Body
  if AJson.TryGetValue<TJSONObject>('body', LFrom) then
  begin
    LFrom.TryGetValue<string>('content', Result.BodyHTML);
    // Graph retorna HTML, você pode converter para texto se necessário
    Result.BodyText := Result.BodyHTML; // Simplificado
  end;
  
  // Is Read
  AJson.TryGetValue<Boolean>('isRead', Result.IsRead);
  
  // Has Attachments
  AJson.TryGetValue<Boolean>('hasAttachments', Result.HasAttachments);
end;}

// ============================================================================
// IMAP (Fallback para servidores não-Microsoft)
// ============================================================================

function TEmailReaderService.ReadViaIMAP(const AConfig: TEmailConfig;
  AFolder: TEmailFolder; AMaxCount: Integer; sOverride: String): TEmailList;
var
  LIMAP: TIdIMAP4;
  LMsg: TIdMessage;
  I, J, LTotalOnServer, LFetchCount, LStartIndex, LEndIndex, LResultIndex: Integer;
  LMailbox: string;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
  LAtt: TIdAttachment;
  LTextPart: TIdText;
  LStream: TMemoryStream;
  LUserPass: TIdUserPassProvider; // <-- ADICIONE AQUI
  //LMailboxes: TStringList;
begin
  SetLength(Result, 0);

  LIMAP := TIdIMAP4.Create(nil);
  try
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LIMAP);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];

    // Aumenta o limite para 4MB (4194304 bytes)
    // Isso evita que o Indy trave com linhas gigantes de HTML ou Base64
    LSSLIO.MaxLineLength := 4194304;

    LIMAP.IOHandler := LSSLIO;
    LIMAP.Host := AConfig.IMAPHost.Trim;
    LIMAP.Port := AConfig.IMAPPort;

    // Definir o modo de conexão (Agora o Indy aceita, pois o IOHandler é SSL)
    if AConfig.SecurityType = stSTARTTLS then
      LIMAP.UseTLS := utUseExplicitTLS
    else
      LIMAP.UseTLS := utUseImplicitTLS;

    // Definir a versão do protocolo (TLS 1.2, 1.3, etc.)
    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
      // svTLSv1_3: LSSLIO.SSLOptions.Method := sslvTLSv1_3; // Requer DLLs da OpenSSL 1.1.1+
    end;

    // Para OAuth2 no IMAP, o mesmo esquema do SMTP:
    // Username = e-mail, Password = access token
    //LIMAP.Username := AConfig.FromEmail.Trim;
    //LIMAP.Password := AConfig.SMTPPass.Trim;
    //LIMAP.AuthType := iatUserPass; // Ou configurar SASL XOAUTH2

    // Configuração de Auth via SASL (Injeção de Dependência)
    LUserPass := TIdUserPassProvider.Create(LIMAP);
    ConfigureAuthIMAP(LIMAP, LUserPass, AConfig);

    InternalLog('Conectando ao IMAP: ' + LIMAP.Host.Trim);
    LIMAP.Connect;
    try
      case AFolder of
        efInbox: LMailbox := 'INBOX';
        efSent: LMailbox := 'INBOX.Sent';
        efDrafts: LMailbox := 'INBOX.Drafts';
        efTrash: LMailbox := 'INBOX.Trash';
        efArchive: LMailbox := 'INBOX.Archive';
        efOutbox: LMailbox := 'Outbox';
        efSpam: LMailbox := 'INBOX.spam';
        efJunk: LMailbox := 'INBOX.Junk';
      else
        LMailbox := 'INBOX';
      end;

      if sOverride.Trim <> '' then
        LMailbox := sOverride.Trim; //Me permite pegar qualquer mailbox de qualquer provedor que eu quiser

      {LMailboxes := TStringList.Create;
      try
        if LIMAP.ListMailBoxes(LMailboxes) then
        begin
          InternalLog('--- Pastas disponíveis no servidor ---');
          for I := 0 to LMailboxes.Count - 1 do
          begin
            InternalLog(LMailboxes[I]);
          end;
        end
        else
        begin
          InternalLog('Não foi possível listar as pastas.');
        end;
      finally
        LMailboxes.Free;
      end;}

      LIMAP.SelectMailBox(LMailbox);
      LTotalOnServer := LIMAP.MailBox.TotalMsgs;
      InternalLog(Format('Total de mensagens na caixa %s: %d', [LMailbox, LTotalOnServer]));

      // Quantos e-mails vamos efetivamente baixar?
      LFetchCount := LTotalOnServer;
      if LFetchCount > AMaxCount then
        LFetchCount := AMaxCount;

      if LFetchCount = 0 then Exit; // Caixa vazia

      SetLength(Result, LFetchCount);

      // CÁLCULO DO "ORDER BY DESC":
      // Se temos 1000 mensagens e queremos as 50 mais recentes.
      // O índice da mais recente é 1000. O índice da 50ª mais recente é 951.
      LEndIndex := LTotalOnServer;
      LStartIndex := LTotalOnServer - LFetchCount + 1;
      if LStartIndex < 1 then LStartIndex := 1; // Segurança

      LResultIndex := 0; // Índice do nosso Array (Result)

      // Loop de trás para frente (do mais recente para o mais antigo)
      for I := LEndIndex downto LStartIndex do
      begin
        LMsg := TIdMessage.Create(nil);
        try
          InternalLog(Format('Baixando mensagem %d (Server ID: %d)...', [LResultIndex + 1, I]).Trim);

          // Use RetrievePeek para baixar o e-mail sem alterar as flags no servidor (ex: não marcar como lido).
          // A flag de "Lido" só deve ser enviada quando o usuário der um duplo clique e abrir o .eml.
          LIMAP.RetrievePeek(I, LMsg);
          //LIMAP.Retrieve(I, LMsg); // Mais recentes primeiro

          // =================================================================
          // IDENTIFICAÇÃO E THREADING
          // =================================================================
          Result[LResultIndex].Id := IntToStr(I).Trim;
          Result[LResultIndex].MessageId := LMsg.MsgId.Trim;
          Result[LResultIndex].Subject := LMsg.Subject.Trim;

          // =================================================================
          // REMETENTES E DESTINATÁRIOS COMPLETOS
          // =================================================================
          Result[LResultIndex].FromEmail := LMsg.From.Address.Trim;
          Result[LResultIndex].FromName := LMsg.From.Name.Trim;
          if Assigned(LMsg.Sender) then
            Result[LResultIndex].SenderEmail := LMsg.Sender.Address.Trim;

          SetLength(Result[LResultIndex].ToList, LMsg.Recipients.Count);
          for J := 0 to LMsg.Recipients.Count - 1 do
            Result[LResultIndex].ToList[J] := LMsg.Recipients[J].Address.Trim;

          SetLength(Result[LResultIndex].CcList, LMsg.CCList.Count);
          for J := 0 to LMsg.CCList.Count - 1 do
            Result[LResultIndex].CcList[J] := LMsg.CCList[J].Address.Trim;

          SetLength(Result[LResultIndex].BccList, LMsg.BccList.Count);
          for J := 0 to LMsg.BccList.Count - 1 do
            Result[LResultIndex].BccList[J] := LMsg.BccList[J].Address.Trim;

          SetLength(Result[LResultIndex].ReplyToList, LMsg.ReplyTo.Count);
          for J := 0 to LMsg.ReplyTo.Count - 1 do
            Result[LResultIndex].ReplyToList[J] := LMsg.ReplyTo[J].Address.Trim;

          // =================================================================
          // DATAS E PRIORIDADE
          // =================================================================
          Result[LResultIndex].SentAt := LMsg.Date;
          Result[LResultIndex].ReceivedAt := LMsg.Date; // IMAP nem sempre tem ReceivedAt separado
          Result[LResultIndex].InReplyTo := LMsg.InReplyTo.Trim;
          Result[LResultIndex].References := LMsg.References.Trim;
          Result[LResultIndex].Organization := LMsg.Organization.Trim;
          Result[LResultIndex].ReceiptRecipient := LMsg.ReceiptRecipient.Text.Trim;

          case LMsg.Priority of
            mpHighest: Result[LResultIndex].Priority := epHighest;
            mpHigh:    Result[LResultIndex].Priority := epHigh;
            mpLow:     Result[LResultIndex].Priority := epLow;
            mpLowest:  Result[LResultIndex].Priority := epLowest;
          else
            Result[LResultIndex].Priority := epNormal;
          end;

          // =================================================================
          // FLAGS (Suportado nativamente pelo IMAP)
          // =================================================================
          Result[LResultIndex].IsRead := mfSeen in LMsg.Flags;
          Result[LResultIndex].IsFlagged := mfFlagged in LMsg.Flags;
          Result[LResultIndex].IsAnswered := mfAnswered in LMsg.Flags;
          Result[LResultIndex].IsDraft := mfDraft in LMsg.Flags;

          // =================================================================
          // CORPO E ANEXOS (Parse do MIME)
          // =================================================================
          Result[LResultIndex].BodyText := FixIndyCharset(LMsg.Body.Text.Trim, LMsg.CharSet.Trim); //LMsg.Body.Text.Trim;
          Result[LResultIndex].CharSet := LMsg.CharSet.Trim;
          Result[LResultIndex].HasAttachments := LMsg.MessageParts.Count > 0;

          // 1. Pré-contagem de anexos para alocar memória uma única vez (Performance!)
          var LAttCount := 0;
          for J := 0 to LMsg.MessageParts.Count - 1 do
            if LMsg.MessageParts[J] is TIdAttachment then
              Inc(LAttCount);

          SetLength(Result[LResultIndex].Attachments, LAttCount);
          var LAttIdx := 0; // Índice do array de anexos

          // 2. Processamento das partes da mensagem
          for J := 0 to LMsg.MessageParts.Count - 1 do
          begin
            if LMsg.MessageParts[J] is TIdText then
            begin
              LTextPart := TIdText(LMsg.MessageParts[J]);
              if Pos('text/html', LTextPart.ContentType) > 0 then
                Result[LResultIndex].BodyHTML := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim) //LTextPart.Body.Text.Trim
              else if Pos('text/plain', LTextPart.ContentType) > 0 then
                Result[LResultIndex].BodyText := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim); //LTextPart.Body.Text.Trim;
            end
            else if LMsg.MessageParts[J] is TIdAttachment then
            begin
              LAtt := TIdAttachment(LMsg.MessageParts[J]);
              var LNewAtt: TEmailAttachment;

              LNewAtt.FileName := LAtt.FileName.Trim;
              LNewAtt.Name := LAtt.Name.Trim;
              LNewAtt.ContentType := LAtt.ContentType.Trim;
              LNewAtt.ContentID := LAtt.ContentID.Trim;
              LNewAtt.ContentLocation := LAtt.ContentLocation.Trim;
              LNewAtt.ContentDescription := LAtt.ContentDescription.Trim;
              LNewAtt.IsInline := (Pos('inline', LAtt.ContentDisposition.Trim) > 0) or (LAtt.ContentID.Trim <> '');
              LNewAtt.Size := LAtt.InstanceSize;

              // Extrair bytes do anexo
              LStream := TMemoryStream.Create;
              try
                LAtt.SaveToStream(LStream);
                SetLength(LNewAtt.ContentBytes, LStream.Size);
                LStream.Position := 0;
                LStream.ReadBuffer(LNewAtt.ContentBytes[0], LStream.Size);
              finally
                LStream.Free;
              end;

              // Atribuição direta no índice correto (Sem SetLength no loop!)
              Result[LResultIndex].Attachments[LAttIdx] := LNewAtt;
              Inc(LAttIdx);
            end;
          end;

        finally
          LMsg.Free;
        end;

        if Assigned(FOnProgress) then
          FOnProgress(LResultIndex + 1, LFetchCount, Result[LResultIndex].Subject.Trim);

        Inc(LResultIndex); // Avança no array Result
      end;

    finally
      LIMAP.Disconnect;
    end;
  finally
    LIMAP.Free;
  end;
end;

{function TEmailReaderService.ReadViaIMAP(const AConfig: TEmailConfig;
  AFolder: TEmailFolder; AMaxCount: Integer): TEmailList;
var
  LIMAP: TIdIMAP4;
  LMsg: TIdMessage;
  I, J, LMsgCount: Integer;
  LMailbox: string;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
  LAtt: TIdAttachment;
  LTextPart: TIdText;
begin
  SetLength(Result, 0);

  LIMAP := TIdIMAP4.Create(nil);
  try
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LIMAP);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];
    LIMAP.IOHandler := LSSLIO;
    LIMAP.Host := AConfig.IMAPHost.Trim; // Adicione este campo no TEmailConfig
    LIMAP.Port := AConfig.IMAPPort; // IMAP SSL
    //LIMAP.UseTLS := utUseImplicitTLS;

    // Definir o modo de conexão (Agora o Indy aceita, pois o IOHandler é SSL)
    if AConfig.SecurityType = stSTARTTLS then
      LIMAP.UseTLS := utUseExplicitTLS
    else
      LIMAP.UseTLS := utUseImplicitTLS;

    // Definir a versão do protocolo (TLS 1.2, 1.3, etc.)
    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
      // svTLSv1_3: LSSLIO.SSLOptions.Method := sslvTLSv1_3; // Requer DLLs da OpenSSL 1.1.1+
    end;
    
    // Para OAuth2 no IMAP, o mesmo esquema do SMTP:
    // Username = e-mail, Password = access token
    LIMAP.Username := AConfig.FromEmail.Trim;
    LIMAP.Password := AConfig.SMTPPass.Trim;
    LIMAP.AuthType := iatUserPass; // Ou configurar SASL XOAUTH2
    
    InternalLog('Conectando ao IMAP: ' + LIMAP.Host.Trim);
    LIMAP.Connect;
    try
      case AFolder of
        efInbox: LMailbox := 'INBOX';
        efSent: LMailbox := 'Sent';
        efDrafts: LMailbox := 'Drafts';
        efTrash: LMailbox := 'Trash';
      else
        LMailbox := 'INBOX';
      end;
      
      LIMAP.SelectMailBox(LMailbox);
      LMsgCount := LIMAP.MailBox.TotalMsgs;
      
      if LMsgCount > AMaxCount then
        LMsgCount := AMaxCount;
      
      SetLength(Result, LMsgCount);
      
      for I := 0 to LMsgCount - 1 do
      begin
        LMsg := TIdMessage.Create(nil);
        try
          //LIMAP.Retrieve(LMsgCount - I, LMsg); // Mais recentes primeiro
          LIMAP.RetrievePeek(LMsgCount - I, LMsg); //Use o método RetrievePeek (ou UIDRetrievePeek). Ele baixa o e-mail sem alterar as flags no servidor. A flag de "Lido" só deve ser enviada quando o usuário der um duplo clique e abrir o .eml no Outlook.

          // Identificação
          Result[I].Id := IntToStr(LMsgCount - I);
          Result[I].MessageId := LMsg.MsgId.Trim;
          Result[I].Subject := LMsg.Subject.Trim;

          // Remetentes
          Result[I].FromEmail := LMsg.From.Address.Trim;
          Result[I].FromName := LMsg.From.Name.Trim;
          if Assigned(LMsg.Sender) then
            Result[I].SenderEmail := LMsg.Sender.Address.Trim;

          // Destinatários (To, CC, BCC, Reply-To)
          SetLength(Result[I].ToList, LMsg.Recipients.Count);
          for J := 0 to LMsg.Recipients.Count - 1 do
            Result[I].ToList[J] := LMsg.Recipients[J].Address.Trim;

          SetLength(Result[I].CcList, LMsg.CCList.Count);
          for J := 0 to LMsg.CCList.Count - 1 do
            Result[I].CcList[J] := LMsg.CCList[J].Address.Trim;

          SetLength(Result[I].BccList, LMsg.BccList.Count);
          for J := 0 to LMsg.BccList.Count - 1 do
            Result[I].BccList[J] := LMsg.BccList[J].Address.Trim;

          SetLength(Result[I].ReplyToList, LMsg.ReplyTo.Count);
          for J := 0 to LMsg.ReplyTo.Count - 1 do
            Result[I].ReplyToList[J] := LMsg.ReplyTo[J].Address.Trim;

          // Datas e Threading
          Result[I].SentAt := LMsg.Date;
          Result[I].ReceivedAt := LMsg.Date; // IMAP nem sempre tem ReceivedAt separado
          Result[I].InReplyTo := LMsg.InReplyTo.Trim;
          Result[I].References := LMsg.References.Trim;
          Result[I].Organization := LMsg.Organization.Trim;
          Result[I].ReceiptRecipient := LMsg.ReceiptRecipient.Text.Trim;

          // Prioridade
          case LMsg.Priority of
            mpHighest: Result[I].Priority := epHighest;
            mpHigh:    Result[I].Priority := epHigh;
            mpLow:     Result[I].Priority := epLow;
            mpLowest:  Result[I].Priority := epLowest;
          else
            Result[I].Priority := epNormal;
          end;

          // Flags (Lido, Sinalizado, Respondido)
          Result[I].IsRead := mfSeen in LMsg.Flags;
          Result[I].IsFlagged := mfFlagged in LMsg.Flags;
          Result[I].IsAnswered := mfAnswered in LMsg.Flags;
          Result[I].IsDraft := mfDraft in LMsg.Flags;

          // Corpo e Anexos
          Result[I].BodyText := FixIndyCharset(LMsg.Body.Text.Trim, LMsg.CharSet.Trim); //LMsg.Body.Text.Trim;
          Result[I].CharSet := LMsg.CharSet;
          Result[I].HasAttachments := LMsg.MessageParts.Count > 0;

          // Processar MessageParts (Corpo HTML e Anexos)
          for J := 0 to LMsg.MessageParts.Count - 1 do
          begin
            if LMsg.MessageParts[J] is TIdText then
            begin
              LTextPart := TIdText(LMsg.MessageParts[J]);
              if Pos('text/html', LTextPart.ContentType) > 0 then
                Result[I].BodyHTML := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim) //LTextPart.Body.Text.Trim
              else if Pos('text/plain', LTextPart.ContentType) > 0 then
                Result[I].BodyText := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim); //LTextPart.Body.Text.Trim;
            end
            else if LMsg.MessageParts[J] is TIdAttachment then
            begin
              LAtt := TIdAttachment(LMsg.MessageParts[J]);
              var LNewAtt: TEmailAttachment;
              LNewAtt.FileName := LAtt.FileName.Trim;
              LNewAtt.Name := LAtt.Name.Trim;
              LNewAtt.ContentType := LAtt.ContentType.Trim;
              LNewAtt.ContentID := LAtt.ContentID.Trim;
              LNewAtt.ContentLocation := LAtt.ContentLocation.Trim;
              LNewAtt.ContentDescription := LAtt.ContentDescription.Trim;
              LNewAtt.IsInline := (Pos('inline', LAtt.ContentDisposition.Trim) > 0) or (LAtt.ContentID.Trim <> '');
              LNewAtt.Size := LAtt.InstanceSize;

              // Extrair bytes do anexo
              var LStream := TMemoryStream.Create;
              try
                LAtt.SaveToStream(LStream);
                SetLength(LNewAtt.ContentBytes, LStream.Size);
                LStream.Position := 0;
                LStream.ReadBuffer(LNewAtt.ContentBytes[0], LStream.Size);
              finally
                LStream.Free;
              end;

              SetLength(Result[I].Attachments, Length(Result[I].Attachments) + 1);
              Result[I].Attachments[High(Result[I].Attachments)] := LNewAtt;
            end;
          end;
          
        finally
          LMsg.Free;
        end;
        
        if Assigned(FOnProgress) then
          FOnProgress(I + 1, LMsgCount, Result[I].Subject.Trim);
      end;
      
    finally
      LIMAP.Disconnect;
    end;
  finally
    LIMAP.Free;
  end;
end;}

//Versao 1
{function TEmailReaderService.ReadViaIMAP(const AConfig: TEmailConfig;
  AFolder: TEmailFolder; AMaxCount: Integer): TEmailList;
var
  LIMAP: TIdIMAP4;
  LMsg: TIdMessage;
  I, LMsgCount: Integer;
  LMailbox: string;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
begin
  SetLength(Result, 0);

  LIMAP := TIdIMAP4.Create(nil);
  try
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LIMAP);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];
    LIMAP.IOHandler := LSSLIO;
    LIMAP.Host := AConfig.IMAPHost.Trim; // Adicione este campo no TEmailConfig
    LIMAP.Port := AConfig.IMAPPort; // IMAP SSL
    //LIMAP.UseTLS := utUseImplicitTLS;

    // Definir o modo de conexão (Agora o Indy aceita, pois o IOHandler é SSL)
    if AConfig.SecurityType = stSTARTTLS then
      LIMAP.UseTLS := utUseExplicitTLS
    else
      LIMAP.UseTLS := utUseImplicitTLS;

    // Definir a versão do protocolo (TLS 1.2, 1.3, etc.)
    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
      // svTLSv1_3: LSSLIO.SSLOptions.Method := sslvTLSv1_3; // Requer DLLs da OpenSSL 1.1.1+
    end;

    // Para OAuth2 no IMAP, o mesmo esquema do SMTP:
    // Username = e-mail, Password = access token
    LIMAP.Username := AConfig.FromEmail.Trim;
    LIMAP.Password := AConfig.SMTPPass.Trim;
    LIMAP.AuthType := iatUserPass; // Ou configurar SASL XOAUTH2

    InternalLog('Conectando ao IMAP: ' + LIMAP.Host.Trim);
    LIMAP.Connect;
    try
      case AFolder of
        efInbox: LMailbox := 'INBOX';
        efSent: LMailbox := 'Sent';
        efDrafts: LMailbox := 'Drafts';
        efTrash: LMailbox := 'Trash';
      else
        LMailbox := 'INBOX';
      end;

      LIMAP.SelectMailBox(LMailbox);
      LMsgCount := LIMAP.MailBox.TotalMsgs;

      if LMsgCount > AMaxCount then
        LMsgCount := AMaxCount;

      SetLength(Result, LMsgCount);

      for I := 0 to LMsgCount - 1 do
      begin
        LMsg := TIdMessage.Create(nil);
        try
          LIMAP.Retrieve(LMsgCount - I, LMsg); // Mais recentes primeiro

          Result[I].Id := IntToStr(LMsgCount - I).Trim;
          Result[I].Subject := LMsg.Subject.Trim;
          Result[I].FromEmail := LMsg.From.Address.Trim;
          Result[I].FromName := LMsg.From.Name.Trim;
          Result[I].ReceivedAt := LMsg.Date;
          Result[I].BodyText := LMsg.Body.Text.Trim;
          Result[I].IsRead := False; // IMAP precisa de flag

        finally
          LMsg.Free;
        end;

        if Assigned(FOnProgress) then
          FOnProgress(I + 1, LMsgCount, Result[I].Subject);
      end;

    finally
      LIMAP.Disconnect;
    end;
  finally
    LIMAP.Free;
  end;
end;}

// ============================================================================
// POP3
// ============================================================================

function TEmailReaderService.ReadViaPOP3(const AConfig: TEmailConfig; AMaxCount: Integer): TEmailList;
var
  LPOP3: TIdPOP3;
  LMsg: TIdMessage;
  I, J, LTotalOnServer, LFetchCount, LStartIndex, LEndIndex, LResultIndex: Integer;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
  LAtt: TIdAttachment;
  LTextPart: TIdText;
  LStream: TMemoryStream;
  LUserPass: TIdUserPassProvider; // <-- ADICIONE AQUI
begin
  SetLength(Result, 0);

  LPOP3 := TIdPOP3.Create(nil);
  try
    // Configuração de conexão (SSL/TLS)
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LPOP3);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];

    // ADICIONE ESTA LINHA: Aumenta o limite para 4MB (4194304 bytes)
    // Isso evita que o Indy trave com linhas gigantes de HTML ou Base64
    LSSLIO.MaxLineLength := 4194304;

    LPOP3.IOHandler := LSSLIO;
    LPOP3.Host := AConfig.POPHost.Trim;
    LPOP3.Port := AConfig.POPPort;

    if AConfig.SecurityType = stSTARTTLS then
      LPOP3.UseTLS := utUseExplicitTLS
    else
      LPOP3.UseTLS := utUseImplicitTLS;

    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
    end;

    //LPOP3.Username := AConfig.FromEmail.Trim;
    //LPOP3.Password := AConfig.SMTPPass.Trim;

    // Configuração de Auth via SASL (Injeção de Dependência)
    LUserPass := TIdUserPassProvider.Create(LPOP3);
    ConfigureAuthPOP3(LPOP3, LUserPass, AConfig);

    InternalLog('Conectando ao POP3: ' + LPOP3.Host.Trim + ':' + IntToStr(LPOP3.Port).Trim);

    LPOP3.Connect;
    try
      LTotalOnServer := LPOP3.CheckMessages;
      InternalLog(Format('Total de mensagens no servidor: %d', [LTotalOnServer]));

      // Quantos e-mails vamos efetivamente baixar?
      LFetchCount := LTotalOnServer;
      if LFetchCount > AMaxCount then
        LFetchCount := AMaxCount;

      if LFetchCount = 0 then Exit; // Caixa vazia

      SetLength(Result, LFetchCount);

      // CÁLCULO DO "ORDER BY DESC":
      // Se temos 1000 mensagens e queremos as 50 mais recentes.
      // O índice da mais recente é 1000. O índice da 50ª mais recente é 951.
      LEndIndex := LTotalOnServer;
      LStartIndex := LTotalOnServer - LFetchCount + 1;
      if LStartIndex < 1 then LStartIndex := 1; // Segurança

      LResultIndex := 0; // Índice do nosso Array (Result)

      // Loop de trás para frente (do mais recente para o mais antigo)
      for I := LEndIndex downto LStartIndex do
      begin
        LMsg := TIdMessage.Create(nil);
        try
          InternalLog(Format('Baixando mensagem %d (Server ID: %d)...', [LResultIndex + 1, I]).Trim);
          LPOP3.Retrieve(I, LMsg);

          // =================================================================
          // IDENTIFICAÇÃO E THREADING
          // =================================================================
          Result[LResultIndex].Id := IntToStr(I).Trim;
          Result[LResultIndex].MessageId := LMsg.MsgId.Trim;
          Result[LResultIndex].Subject := LMsg.Subject.Trim.Trim;

          // =================================================================
          // REMETENTES E DESTINATÁRIOS COMPLETOS
          // =================================================================
          Result[LResultIndex].FromEmail := LMsg.From.Address.Trim.Trim;
          Result[LResultIndex].FromName := LMsg.From.Name.Trim.Trim;
          if Assigned(LMsg.Sender) then
            Result[LResultIndex].SenderEmail := LMsg.Sender.Address.Trim.Trim;

          SetLength(Result[LResultIndex].ToList, LMsg.Recipients.Count);
          for J := 0 to LMsg.Recipients.Count - 1 do
            Result[LResultIndex].ToList[J] := LMsg.Recipients[J].Address.Trim;

          SetLength(Result[LResultIndex].CcList, LMsg.CCList.Count);
          for J := 0 to LMsg.CCList.Count - 1 do
            Result[LResultIndex].CcList[J] := LMsg.CCList[J].Address.Trim;

          SetLength(Result[LResultIndex].BccList, LMsg.BccList.Count);
          for J := 0 to LMsg.BccList.Count - 1 do
            Result[LResultIndex].BccList[J] := LMsg.BccList[J].Address.Trim;

          SetLength(Result[LResultIndex].ReplyToList, LMsg.ReplyTo.Count);
          for J := 0 to LMsg.ReplyTo.Count - 1 do
            Result[LResultIndex].ReplyToList[J] := LMsg.ReplyTo[J].Address.Trim;

          // =================================================================
          // DATAS E PRIORIDADE
          // =================================================================
          // O protocolo POP3 NÃO suporta flags de servidor (Lido, Sinalizado, etc).
          // Ele apenas sabe se a mensagem existe ou foi marcada para deleção (DELE).
          // Por isso, assumimos que o que foi baixado via POP3 já é "Lido".
          Result[LResultIndex].SentAt := LMsg.Date;
          Result[LResultIndex].ReceivedAt := LMsg.Date;
          Result[LResultIndex].InReplyTo := LMsg.InReplyTo.Trim;
          Result[LResultIndex].References := LMsg.References.Trim;
          Result[LResultIndex].Organization := LMsg.Organization.Trim;
          Result[LResultIndex].ReceiptRecipient := LMsg.ReceiptRecipient.Text.Trim;

          case LMsg.Priority of
            mpHighest: Result[LResultIndex].Priority := epHighest;
            mpHigh:    Result[LResultIndex].Priority := epHigh;
            mpLow:     Result[LResultIndex].Priority := epLow;
            mpLowest:  Result[LResultIndex].Priority := epLowest;
          else
            Result[LResultIndex].Priority := epNormal;
          end;

          // =================================================================
          // FLAGS (Limitação do POP3)
          // =================================================================
          Result[LResultIndex].IsRead := True;
          Result[LResultIndex].IsFlagged := False;
          Result[LResultIndex].IsAnswered := False;
          Result[LResultIndex].IsDraft := False;

          // =================================================================
          // CORPO E ANEXOS (Parse do MIME)
          // =================================================================
          Result[LResultIndex].BodyText := FixIndyCharset(LMsg.Body.Text.Trim, LMsg.CharSet.Trim); //LMsg.Body.Text.Trim;
          Result[LResultIndex].CharSet := LMsg.CharSet.Trim;
          Result[LResultIndex].HasAttachments := LMsg.MessageParts.Count > 0;

          // 1. Pré-contagem de anexos para alocar memória uma única vez (Performance!)
          var LAttCount := 0;
          for J := 0 to LMsg.MessageParts.Count - 1 do
            if LMsg.MessageParts[J] is TIdAttachment then
              Inc(LAttCount);

          SetLength(Result[LResultIndex].Attachments, LAttCount);
          var LAttIdx := 0; // Índice do array de anexos

          // 2. Processamento das partes da mensagem
          for J := 0 to LMsg.MessageParts.Count - 1 do
          begin
            if LMsg.MessageParts[J] is TIdText then
            begin
              LTextPart := TIdText(LMsg.MessageParts[J]);
              if Pos('text/html', LTextPart.ContentType) > 0 then
                Result[LResultIndex].BodyHTML := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim) //LTextPart.Body.Text.Trim
              else if Pos('text/plain', LTextPart.ContentType) > 0 then
                Result[LResultIndex].BodyText := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim); //LTextPart.Body.Text.Trim;
            end
            else if LMsg.MessageParts[J] is TIdAttachment then
            begin
              LAtt := TIdAttachment(LMsg.MessageParts[J]);
              var LNewAtt: TEmailAttachment;

              LNewAtt.FileName := LAtt.FileName.Trim;
              LNewAtt.Name := LAtt.Name.Trim;
              LNewAtt.ContentType := LAtt.ContentType.Trim;
              LNewAtt.ContentID := LAtt.ContentID.Trim;
              LNewAtt.ContentLocation := LAtt.ContentLocation.Trim;
              LNewAtt.ContentDescription := LAtt.ContentDescription.Trim;
              LNewAtt.IsInline := (Pos('inline', LAtt.ContentDisposition.Trim) > 0) or (LAtt.ContentID.Trim <> '');
              LNewAtt.Size := LAtt.InstanceSize;

              LStream := TMemoryStream.Create;
              try
                LAtt.SaveToStream(LStream);
                SetLength(LNewAtt.ContentBytes, LStream.Size);
                LStream.Position := 0;
                LStream.ReadBuffer(LNewAtt.ContentBytes[0], LStream.Size);
              finally
                LStream.Free;
              end;

              // Atribuição direta no índice correto (Sem SetLength no loop!)
              Result[LResultIndex].Attachments[LAttIdx] := LNewAtt;
              Inc(LAttIdx);
            end;
          end;

        finally
          LMsg.Free;
        end;

        if Assigned(FOnProgress) then
          FOnProgress(LResultIndex + 1, LFetchCount, Result[LResultIndex].Subject);

        Inc(LResultIndex); // Avança no array Result
      end;
    finally
      LPOP3.Disconnect;
    end;
  finally
    LPOP3.Free;
  end;
end;

//Versao 2
{function TEmailReaderService.ReadViaPOP3(const AConfig: TEmailConfig; AMaxCount: Integer): TEmailList;
var
  LPOP3: TIdPOP3;
  LMsg: TIdMessage;
  I, J, LMsgCount: Integer;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
  LAtt: TIdAttachment;
  LTextPart: TIdText;
  LStream: TMemoryStream;
begin
  SetLength(Result, 0);

  LPOP3 := TIdPOP3.Create(nil);
  try
    // Configuração de conexão (SSL/TLS)
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LPOP3);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];
    LPOP3.IOHandler := LSSLIO;
    LPOP3.Host := AConfig.POPHost.Trim;
    LPOP3.Port := AConfig.POPPort;

    if AConfig.SecurityType = stSTARTTLS then
      LPOP3.UseTLS := utUseExplicitTLS
    else
      LPOP3.UseTLS := utUseImplicitTLS;

    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
    end;

    LPOP3.Username := AConfig.FromEmail.Trim;
    LPOP3.Password := AConfig.SMTPPass.Trim;

    InternalLog('Conectando ao POP3: ' + LPOP3.Host.Trim + ':' + IntToStr(LPOP3.Port).Trim);

    LPOP3.Connect;
    try
      LMsgCount := LPOP3.CheckMessages;
      InternalLog(Format('Total de mensagens no servidor: %d', [LMsgCount]));

      if LMsgCount > AMaxCount then
        LMsgCount := AMaxCount;

      SetLength(Result, LMsgCount);

      for I := 1 to LMsgCount do
      begin
        LMsg := TIdMessage.Create(nil);
        try
          InternalLog(Format('Baixando mensagem %d/%d...', [I, LMsgCount]).Trim);
          LPOP3.Retrieve(I, LMsg);

          // =================================================================
          // IDENTIFICAÇÃO E THREADING
          // =================================================================
          // DICA DE OURO: O POP3 usa um ID sequencial (1 a N) que MUDA se um
          // e-mail for deletado no servidor. O ID estável real é o Message-ID do header!
          Result[I - 1].Id := IntToStr(I).Trim; // ID da sessão (Volátil)
          Result[I - 1].MessageId := LMsg.MsgId.Trim; // ID Global (Estável - Use para salvar no seu DB!)
          Result[I - 1].Subject := LMsg.Subject.Trim;

          // =================================================================
          // REMETENTES E DESTINATÁRIOS COMPLETOS
          // =================================================================
          Result[I - 1].FromEmail := LMsg.From.Address.Trim;
          Result[I - 1].FromName := LMsg.From.Name.Trim;
          if Assigned(LMsg.Sender) then
            Result[I - 1].SenderEmail := LMsg.Sender.Address.Trim;

          SetLength(Result[I - 1].ToList, LMsg.Recipients.Count);
          for J := 0 to LMsg.Recipients.Count - 1 do
            Result[I - 1].ToList[J] := LMsg.Recipients[J].Address.Trim;

          SetLength(Result[I - 1].CcList, LMsg.CCList.Count);
          for J := 0 to LMsg.CCList.Count - 1 do
            Result[I - 1].CcList[J] := LMsg.CCList[J].Address.Trim;

          SetLength(Result[I - 1].BccList, LMsg.BccList.Count);
          for J := 0 to LMsg.BccList.Count - 1 do
            Result[I - 1].BccList[J] := LMsg.BccList[J].Address.Trim;

          SetLength(Result[I - 1].ReplyToList, LMsg.ReplyTo.Count);
          for J := 0 to LMsg.ReplyTo.Count - 1 do
            Result[I - 1].ReplyToList[J] := LMsg.ReplyTo[J].Address.Trim;

          // =================================================================
          // DATAS E PRIORIDADE
          // =================================================================
          Result[I - 1].SentAt := LMsg.Date;
          Result[I - 1].ReceivedAt := LMsg.Date; // POP3 não guarda data de recebimento no server
          Result[I - 1].InReplyTo := LMsg.InReplyTo.Trim;
          Result[I - 1].References := LMsg.References.Trim;
          Result[I - 1].Organization := LMsg.Organization.Trim;
          Result[I - 1].ReceiptRecipient := LMsg.ReceiptRecipient.Text.Trim;

          case LMsg.Priority of
            mpHighest: Result[I - 1].Priority := epHighest;
            mpHigh:    Result[I - 1].Priority := epHigh;
            mpLow:     Result[I - 1].Priority := epLow;
            mpLowest:  Result[I - 1].Priority := epLowest;
          else
            Result[I - 1].Priority := epNormal;
          end;

          // =================================================================
          // FLAGS (Limitação do POP3)
          // =================================================================
          // O protocolo POP3 NÃO suporta flags de servidor (Lido, Sinalizado, etc).
          // Ele apenas sabe se a mensagem existe ou foi marcada para deleção (DELE).
          // Por isso, assumimos que o que foi baixado via POP3 já é "Lido".
          Result[I - 1].IsRead := True;
          Result[I - 1].IsFlagged := False;
          Result[I - 1].IsAnswered := False;
          Result[I - 1].IsDraft := False;

          // =================================================================
          // CORPO E ANEXOS (Parse do MIME)
          // =================================================================
          Result[I - 1].BodyText := FixIndyCharset(LMsg.Body.Text.Trim, LMsg.CharSet.Trim); //LMsg.Body.Text.Trim;
          Result[I - 1].CharSet := LMsg.CharSet.Trim;
          Result[I - 1].HasAttachments := LMsg.MessageParts.Count > 0;

          for J := 0 to LMsg.MessageParts.Count - 1 do
          begin
            if LMsg.MessageParts[J] is TIdText then
            begin
              LTextPart := TIdText(LMsg.MessageParts[J]);
              if Pos('text/html', LTextPart.ContentType) > 0 then
                Result[I - 1].BodyHTML := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim) //LTextPart.Body.Text.Trim
              else if Pos('text/plain', LTextPart.ContentType) > 0 then
                Result[I - 1].BodyText := FixIndyCharset(LTextPart.Body.Text.Trim, LTextPart.CharSet.Trim); //LTextPart.Body.Text.Trim;
            end
            else if LMsg.MessageParts[J] is TIdAttachment then
            begin
              LAtt := TIdAttachment(LMsg.MessageParts[J]);
              var LNewAtt: TEmailAttachment;
              LNewAtt.FileName := LAtt.FileName.Trim;
              LNewAtt.Name := LAtt.Name.Trim;
              LNewAtt.ContentType := LAtt.ContentType.Trim;
              LNewAtt.ContentID := LAtt.ContentID.Trim;
              LNewAtt.ContentLocation := LAtt.ContentLocation.Trim;
              LNewAtt.ContentDescription := LAtt.ContentDescription.Trim;
              LNewAtt.IsInline := (Pos('inline', LAtt.ContentDisposition.Trim) > 0) or (LAtt.ContentID.Trim <> '');
              LNewAtt.Size := LAtt.InstanceSize;

              // Extrai os bytes do anexo para a memória
              LStream := TMemoryStream.Create;
              try
                LAtt.SaveToStream(LStream);
                SetLength(LNewAtt.ContentBytes, LStream.Size);
                LStream.Position := 0;
                LStream.ReadBuffer(LNewAtt.ContentBytes[0], LStream.Size);
              finally
                LStream.Free;
              end;

              SetLength(Result[I - 1].Attachments, Length(Result[I - 1].Attachments) + 1);
              Result[I - 1].Attachments[High(Result[I - 1].Attachments)] := LNewAtt;
            end;
          end;

        finally
          LMsg.Free;
        end;

        if Assigned(FOnProgress) then
          FOnProgress(I, LMsgCount, Result[I - 1].Subject);
      end;
    finally
      LPOP3.Disconnect;
    end;
  finally
    LPOP3.Free;
  end;
end;}

//Versao 1
{function TEmailReaderService.ReadViaPOP3(const AConfig: TEmailConfig; AMaxCount: Integer): TEmailList;
var
  LPOP3: TIdPOP3;
  LMsg: TIdMessage;
  I, LMsgCount: Integer;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
begin
  SetLength(Result, 0);

  LPOP3 := TIdPOP3.Create(nil);
  try
    // Configuração de conexão
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LPOP3);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];
    LPOP3.IOHandler := LSSLIO;
    LPOP3.Host := AConfig.POPHost.Trim; // Adicione POP3Host no TEmailConfig
    LPOP3.Port := AConfig.POPPort; // POP3 SSL
    //LPOP3.UseTLS := utUseImplicitTLS;

    // Definir o modo de conexão (Agora o Indy aceita, pois o IOHandler é SSL)
    if AConfig.SecurityType = stSTARTTLS then
      LPOP3.UseTLS := utUseExplicitTLS
    else
      LPOP3.UseTLS := utUseImplicitTLS;

    // Definir a versão do protocolo (TLS 1.2, 1.3, etc.)
    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
      // svTLSv1_3: LSSLIO.SSLOptions.Method := sslvTLSv1_3; // Requer DLLs da OpenSSL 1.1.1+
    end;

    // OAuth2 no POP3: mesmo esquema do SMTP/IMAP
    // Username = e-mail, Password = access token
    LPOP3.Username := AConfig.FromEmail.Trim;
    LPOP3.Password := AConfig.SMTPPass.Trim;

    InternalLog('Conectando ao POP3: ' + LPOP3.Host.Trim + ':' + IntToStr(LPOP3.Port).Trim);

    LPOP3.Connect;
    try
      // POP3 não tem pastas, sempre é a Inbox
      LMsgCount := LPOP3.CheckMessages;
      InternalLog(Format('Total de mensagens no servidor: %d', [LMsgCount]));

      if LMsgCount > AMaxCount then
        LMsgCount := AMaxCount;

      SetLength(Result, LMsgCount);

      // POP3: mensagens são numeradas de 1 até N
      for I := 1 to LMsgCount do
      begin
        LMsg := TIdMessage.Create(nil);
        try
          InternalLog(Format('Baixando mensagem %d/%d...', [I, LMsgCount]).Trim);
          LPOP3.Retrieve(I, LMsg);

          Result[I - 1].Id := IntToStr(I); // POP3 usa número sequencial
          Result[I - 1].Subject := LMsg.Subject.Trim;
          Result[I - 1].FromEmail := LMsg.From.Address.Trim;
          Result[I - 1].FromName := LMsg.From.Name.Trim;
          Result[I - 1].ReceivedAt := LMsg.Date;
          Result[I - 1].BodyText := LMsg.Body.Text.Trim;
          Result[I - 1].IsRead := True; // POP3 não tem flag de lido
          Result[I - 1].HasAttachments := LMsg.MessageParts.Count > 0;

          // Extrai destinatários
          SetLength(Result[I - 1].ToList, LMsg.Recipients.Count);
          var J: Integer;
          for J := 0 to LMsg.Recipients.Count - 1 do
            Result[I - 1].ToList[J] := LMsg.Recipients[J].Address.Trim;

        finally
          LMsg.Free;
        end;

        if Assigned(FOnProgress) then
          FOnProgress(I, LMsgCount, Result[I - 1].Subject);
      end;

      // OPÇÃO: Apagar mensagens do servidor após baixar
      // LPOP3.DeleteMessages; // CUIDADO: isso apaga tudo!

    finally
      LPOP3.Disconnect;
    end;
  finally
    LPOP3.Free;
  end;
end;}

function TEmailReaderService.MarkAsRead(const AConfig: TEmailConfig; const AMessageId: string): Boolean;
var
  LEndpoint: string;
  LJSON: TJSONObject;
begin
  // PATCH https://graph.microsoft.com/v1.0/me/messages/{id}
  // Body: {"isRead": true}
  Result := False;
  InternalLog('Marcando como lido: ' + AMessageId);
  // Implementação similar ao HttpGet, mas com PATCH
end;

function TEmailReaderService.DeleteEmail(const AConfig: TEmailConfig; const AMessageId: string): Boolean;
begin
  // DELETE https://graph.microsoft.com/v1.0/me/messages/{id}
  Result := False;
  InternalLog('Deletando e-mail: ' + AMessageId);
end;

function TEmailReaderService.GenerateBoundary: string;
begin
  // Gera um boundary único (formato parecido com o que clientes reais usam)
  Result := '----=_Part_' + FormatDateTime('yyyymmddhhnnsszzz', Now).Trim + '_' +
            IntToStr(Random(MaxInt)).Trim;
end;

function TEmailReaderService.GetMailBoxes(const AConfig: TEmailConfig): TStringList;
var
  LIMAP: TIdIMAP4;
  I: Integer;
  LSSLIO: TIdSSLIOHandlerSocketOpenSSL;
  LUserPass: TIdUserPassProvider; // <-- ADICIONE AQUI
begin
  LIMAP := TIdIMAP4.Create(nil);
  try
    LSSLIO := TIdSSLIOHandlerSocketOpenSSL.Create(LIMAP);
    LSSLIO.SSLOptions.Mode := sslmClient;
    LSSLIO.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];

    LIMAP.IOHandler := LSSLIO;
    LIMAP.Host := AConfig.IMAPHost.Trim;
    LIMAP.Port := AConfig.IMAPPort;

    // Definir o modo de conexão (Agora o Indy aceita, pois o IOHandler é SSL)
    if AConfig.SecurityType = stSTARTTLS then
      LIMAP.UseTLS := utUseExplicitTLS
    else
      LIMAP.UseTLS := utUseImplicitTLS;

    // Definir a versão do protocolo (TLS 1.2, 1.3, etc.)
    case AConfig.SSLVersion of
      svSSLv2:   LSSLIO.SSLOptions.Method := sslvSSLv2;
      svSSLv23:  LSSLIO.SSLOptions.Method := sslvSSLv23;
      svSSLv3:   LSSLIO.SSLOptions.Method := sslvSSLv3;
      svTLSv1:   LSSLIO.SSLOptions.Method := sslvTLSv1;
      svTLSv1_1: LSSLIO.SSLOptions.Method := sslvTLSv1_1;
      svTLSv1_2: LSSLIO.SSLOptions.Method := sslvTLSv1_2;
      // svTLSv1_3: LSSLIO.SSLOptions.Method := sslvTLSv1_3; // Requer DLLs da OpenSSL 1.1.1+
    end;

    // Para OAuth2 no IMAP, o mesmo esquema do SMTP:
    // Username = e-mail, Password = access token
    //LIMAP.Username := AConfig.FromEmail.Trim;
    //LIMAP.Password := AConfig.SMTPPass.Trim;
    //LIMAP.AuthType := iatUserPass; // Ou configurar SASL XOAUTH2

    // Configuração de Auth via SASL (Injeção de Dependência)
    LUserPass := TIdUserPassProvider.Create(LIMAP);
    ConfigureAuthIMAP(LIMAP, LUserPass, AConfig);

    InternalLog('Conectando ao IMAP: ' + LIMAP.Host.Trim);
    LIMAP.Connect;
    try
      Result := TStringList.Create;
      if LIMAP.ListMailBoxes(Result) then
      begin
        InternalLog('--- Pastas disponíveis no servidor ---');
        for I := 0 to Result.Count - 1 do
        begin
          InternalLog(Result[I]);
        end;
      end
      else
      begin
        InternalLog('Não foi possível listar as pastas.');
      end;
    finally
      LIMAP.Disconnect;
    end;
  finally
    LIMAP.Free;
  end;
end;

function TEmailReaderService.GetMailboxesGraph(const AConfig: TEmailConfig): TStringList;
var
  LEndpoint, LResponse: string;
  LJson: TJSONValue;
  LValues: TJSONArray;
  I: Integer;
  LObj: TJSONObject;
  LName: string;
begin
  // Graph API expõe as pastas em /mailFolders
  if AConfig.OAuthMethod = omClientCredentials then
    LEndpoint := Format('https://graph.microsoft.com/v1.0/users/%s/mailFolders',
                        [AConfig.FromEmail.Trim])
  else
    LEndpoint := 'https://graph.microsoft.com/v1.0/me/mailFolders';

  LResponse := HttpGet(LEndpoint, FCurrentToken.AccessToken);
  LJson := TJSONObject.ParseJSONValue(LResponse);
  Result := TStringList.Create;
  try
    if LJson is TJSONObject then
      if TJSONObject(LJson).TryGetValue<TJSONArray>('value', LValues) then
      begin
        for I := 0 to LValues.Count - 1 do
        begin
          LObj := LValues.Items[I] as TJSONObject;
          // O Graph tem um campo "displayName" conhecido para pastas padrão
          if LObj.TryGetValue<string>('wellKnownName', LName) then
            Result.Add(LName.Trim);
        end;
      end;
  finally
    LJson.Free;
  end;
end;


function TEmailReaderService.EncodeBase64Folded(const ABytes: TBytes): string;
var
  LBase64: string;
  I: Integer;
begin
  // Codifica em Base64
  LBase64 := TNetEncoding.Base64.EncodeBytesToString(ABytes).Trim;
  Result := '';

  // RFC 2045: linhas de Base64 devem ter no máximo 76 caracteres
  I := 1;
  while I <= Length(LBase64.Trim) do
  begin
    Result := Result.Trim + Copy(LBase64.Trim, I, 76).Trim + #13#10;
    Inc(I, 76);
  end;
end;

// ============================================================================
// GERAÇÃO DE ARQUIVO .EML (Suporte a Respostas, Threading e Inline Images)
// ============================================================================

function TEmailReaderService.EncodeEmailHeader(const AText: string): string;
var
  LBase64: string;
  I: Integer;
  LNeedsEncoding: Boolean;
begin
  LNeedsEncoding := False;
  for I := 1 to Length(AText) do
  begin
    if Ord(AText[I]) > 127 then
    begin
      LNeedsEncoding := True;
      Break;
    end;
  end;

  if not LNeedsEncoding then
    Exit(AText);

  // RFC 2047: =?UTF-8?B?Base64String?=
  LBase64 := TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes(AText));
  Result := '=?UTF-8?B?' + LBase64 + '?=';
end;

function TEmailReaderService.BuildEmlContent(const AEmail: TEmailMessage;
  const AIsReply: Boolean = False): string;
var
  LBoundaryMixed, LBoundaryRelated, LBoundaryAlt: string;
  LPart: TStringList;
  I: Integer;
  LAtt: TEmailAttachment;
  LHasInline, LHasAttachments, LHasText, LHasHTML: Boolean;
  LReplyBody, LSubject, LTo: string;

  procedure AddHeader(const AKey, AValue: string);
  begin
    if AValue.Trim <> '' then
      LPart.Add(AKey + ': ' + AValue);
  end;

begin
  LPart := TStringList.Create;
  try
    LHasInline := AEmail.HasInlineImages;
    LHasAttachments := Length(AEmail.Attachments) > 0;
    // Se for resposta e não houver anexos novos, ainda podemos ter inline images do original
    if AIsReply and not LHasAttachments and not LHasInline then
    begin
      LHasAttachments := False;
      LHasInline := False;
    end;

    LHasText := AEmail.BodyText.Trim <> '';
    LHasHTML := AEmail.BodyHTML.Trim <> '';

    // Gerar Boundaries
    LBoundaryMixed := '----=_Part_Mixed_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '_' + IntToStr(Random(MaxInt));
    LBoundaryRelated := '----=_Part_Related_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '_' + IntToStr(Random(MaxInt));
    LBoundaryAlt := '----=_Part_Alt_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '_' + IntToStr(Random(MaxInt));

    // ============================================================
    // CABEÇALHOS PRINCIPAIS (RFC 822)
    // ============================================================
    AddHeader('From', EncodeEmailHeader(AEmail.FromName) + ' <' + AEmail.FromEmail + '>');

    if AIsReply then
    begin
      // Em respostas, o "To" é o remetente original (ou o Reply-To)
      if Length(AEmail.ReplyToList) > 0 then
        LTo := string.Join(', ', AEmail.ReplyToList)
      else
        LTo := AEmail.FromEmail;
      AddHeader('To', LTo);

      // Subject: Re: ...
      if AEmail.Subject.ToLower.StartsWith('re: ') then
        LSubject := AEmail.Subject
      else
        LSubject := 'Re: ' + AEmail.Subject;
      AddHeader('Subject', EncodeEmailHeader(LSubject));

      // Threading: In-Reply-To e References (CRUCIAL para clientes agruparem a conversa)
      if AEmail.MessageId <> '' then
        AddHeader('In-Reply-To', AEmail.MessageId);

      if AEmail.References <> '' then
        AddHeader('References', AEmail.References + ' ' + AEmail.MessageId)
      else if AEmail.MessageId <> '' then
        AddHeader('References', AEmail.MessageId);
    end
    else
    begin
      AddHeader('To', string.Join(', ', AEmail.ToList));
      if Length(AEmail.CcList) > 0 then AddHeader('Cc', string.Join(', ', AEmail.CcList));
      if Length(AEmail.BccList) > 0 then AddHeader('Bcc', string.Join(', ', AEmail.BccList));
      AddHeader('Subject', EncodeEmailHeader(AEmail.Subject));

      // Preservar threading se estivermos repassando ou reabrindo um rascunho
      if AEmail.InReplyTo <> '' then AddHeader('In-Reply-To', AEmail.InReplyTo);
      if AEmail.References <> '' then AddHeader('References', AEmail.References);
    end;

    AddHeader('Date', DateToISO8601(Now, True));
    AddHeader('MIME-Version', '1.0');

    if AEmail.MessageId <> '' then
      AddHeader('Message-ID', AEmail.MessageId)
    else
      AddHeader('Message-ID', '<' + IntToStr(Random(MaxInt)) + '.' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '@generated.local>');

    if AEmail.Organization <> '' then AddHeader('Organization', EncodeEmailHeader(AEmail.Organization));
    if AEmail.ReceiptRecipient <> '' then AddHeader('Disposition-Notification-To', AEmail.ReceiptRecipient);

    // Prioridade
    case AEmail.Priority of
      epHighest, epHigh:
        begin
          AddHeader('X-Priority', '1');
          AddHeader('Importance', 'High');
        end;
      epLow, epLowest:
        begin
          AddHeader('X-Priority', '5');
          AddHeader('Importance', 'Low');
        end;
    end;

    // ============================================================
    // ESTRUTURA MIME (Multipart)
    // ============================================================
    if LHasAttachments or LHasInline then
      AddHeader('Content-Type', 'multipart/mixed; boundary="' + LBoundaryMixed + '"')
    else if LHasText and LHasHTML then
      AddHeader('Content-Type', 'multipart/alternative; boundary="' + LBoundaryAlt + '"')
    else if LHasHTML then
      AddHeader('Content-Type', 'text/html; charset="utf-8"')
    else
      AddHeader('Content-Type', 'text/plain; charset="utf-8"');

    LPart.Add(''); // Linha em branco separando Headers do Body

    // ============================================================
    // CORPO DA MENSAGEM (Com citação se for resposta)
    // ============================================================
    if AIsReply then
    begin
      LReplyBody := #13#10#13#10 + 'Em ' + FormatDateTime('dd/mm/yyyy hh:nn', AEmail.SentAt) +
                    ', ' + AEmail.FromName + ' <' + AEmail.FromEmail + '> escreveu:' + #13#10;
      // Citar linhas originais com "> "
      var LLines := AEmail.BodyText.Split([#13#10, #10]);
      for var LLine in LLines do
        LReplyBody := LReplyBody + '> ' + LLine + #13#10;
    end;

    // Helper para adicionar partes de texto
    var LAddTextPart := procedure(const AContentType, ABody: string)
    begin
      if LHasAttachments or LHasInline then
        LPart.Add('--' + LBoundaryMixed)
      else if LHasText and LHasHTML then
        LPart.Add('--' + LBoundaryAlt);

      LPart.Add('Content-Type: ' + AContentType + '; charset="utf-8"');
      LPart.Add('Content-Transfer-Encoding: 8bit');
      LPart.Add('');
      LPart.Add(ABody);
    end;

    // Se tiver Mixed ou Related, precisamos abrir as camadas
    if LHasAttachments or LHasInline then
    begin
      LPart.Add('--' + LBoundaryMixed);

      if LHasInline then
      begin
        LPart.Add('Content-Type: multipart/related; boundary="' + LBoundaryRelated + '"');
        LPart.Add('');
        LPart.Add('--' + LBoundaryRelated);

        if LHasText and LHasHTML then
        begin
          LPart.Add('Content-Type: multipart/alternative; boundary="' + LBoundaryAlt + '"');
          LPart.Add('');
          // Text
          LPart.Add('--' + LBoundaryAlt);
          LPart.Add('Content-Type: text/plain; charset="utf-8"');
          LPart.Add('Content-Transfer-Encoding: 8bit');
          LPart.Add('');
          if AIsReply then LPart.Add(LReplyBody) else LPart.Add(AEmail.BodyText);
          // HTML
          LPart.Add('--' + LBoundaryAlt);
          LPart.Add('Content-Type: text/html; charset="utf-8"');
          LPart.Add('Content-Transfer-Encoding: 8bit');
          LPart.Add('');
          LPart.Add(AEmail.BodyHTML);
          // Fechar Alternative
          LPart.Add('--' + LBoundaryAlt + '--');
        end
        else
        begin
          if LHasHTML then
          begin
            LPart.Add('Content-Type: text/html; charset="utf-8"');
            LPart.Add('Content-Transfer-Encoding: 8bit');
            LPart.Add('');
            LPart.Add(AEmail.BodyHTML);
          end
          else
          begin
            LPart.Add('Content-Type: text/plain; charset="utf-8"');
            LPart.Add('Content-Transfer-Encoding: 8bit');
            LPart.Add('');
            if AIsReply then LPart.Add(LReplyBody) else LPart.Add(AEmail.BodyText);
          end;
        end;
      end
      else
      begin
        // Apenas Mixed (Sem inline images), mas com Alternative dentro
        if LHasText and LHasHTML then
        begin
          LPart.Add('Content-Type: multipart/alternative; boundary="' + LBoundaryAlt + '"');
          LPart.Add('');
          // Text
          LPart.Add('--' + LBoundaryAlt);
          LPart.Add('Content-Type: text/plain; charset="utf-8"');
          LPart.Add('Content-Transfer-Encoding: 8bit');
          LPart.Add('');
          if AIsReply then LPart.Add(LReplyBody) else LPart.Add(AEmail.BodyText);
          // HTML
          LPart.Add('--' + LBoundaryAlt);
          LPart.Add('Content-Type: text/html; charset="utf-8"');
          LPart.Add('Content-Transfer-Encoding: 8bit');
          LPart.Add('');
          LPart.Add(AEmail.BodyHTML);
          // Fechar Alternative
          LPart.Add('--' + LBoundaryAlt + '--');
        end
        else
        begin
          if LHasHTML then
          begin
            LPart.Add('Content-Type: text/html; charset="utf-8"');
            LPart.Add('Content-Transfer-Encoding: 8bit');
            LPart.Add('');
            LPart.Add(AEmail.BodyHTML);
          end
          else
          begin
            LPart.Add('Content-Type: text/plain; charset="utf-8"');
            LPart.Add('Content-Transfer-Encoding: 8bit');
            LPart.Add('');
            if AIsReply then LPart.Add(LReplyBody) else LPart.Add(AEmail.BodyText);
          end;
        end;
      end;
    end
    else if LHasText and LHasHTML then
    begin
      // Apenas Alternative
      LPart.Add('--' + LBoundaryAlt);
      LPart.Add('Content-Type: text/plain; charset="utf-8"');
      LPart.Add('Content-Transfer-Encoding: 8bit');
      LPart.Add('');
      if AIsReply then LPart.Add(LReplyBody) else LPart.Add(AEmail.BodyText);

      LPart.Add('--' + LBoundaryAlt);
      LPart.Add('Content-Type: text/html; charset="utf-8"');
      LPart.Add('Content-Transfer-Encoding: 8bit');
      LPart.Add('');
      LPart.Add(AEmail.BodyHTML);
    end
    else
    begin
      // Texto simples
      if AIsReply then LPart.Add(LReplyBody)
      else if LHasHTML then LPart.Add(AEmail.BodyHTML)
      else LPart.Add(AEmail.BodyText);
    end;

    // ============================================================
    // ADICIONAR IMAGENS INLINE (Related)
    // ============================================================
    if LHasInline then
    begin
      for I := 0 to High(AEmail.Attachments) do
      begin
        LAtt := AEmail.Attachments[I];
        if LAtt.IsInline and (LAtt.ContentID <> '') then
        begin
          LPart.Add('');
          LPart.Add('--' + LBoundaryRelated);
          AddHeader('Content-Type', LAtt.ContentType + '; name="' + LAtt.FileName + '"');
          AddHeader('Content-Transfer-Encoding', 'base64');
          AddHeader('Content-Disposition', 'inline; filename="' + LAtt.FileName + '"');
          AddHeader('Content-ID', '<' + LAtt.ContentID + '>');
          LPart.Add('');
          LPart.Add(EncodeBase64Folded(LAtt.ContentBytes));
        end;
      end;
      // Fechar Related
      LPart.Add('');
      LPart.Add('--' + LBoundaryRelated + '--');
    end;

    // ============================================================
    // ADICIONAR ANEXOS NORMAIS (Mixed)
    // ============================================================
    if LHasAttachments then
    begin
      for I := 0 to High(AEmail.Attachments) do
      begin
        LAtt := AEmail.Attachments[I];
        // Pula os que já foram adicionados como Inline
        if LAtt.IsInline and (LAtt.ContentID <> '') then Continue;

        LPart.Add('');
        LPart.Add('--' + LBoundaryMixed);

        if LAtt.ContentType.Trim <> '' then
          AddHeader('Content-Type', LAtt.ContentType + '; name="' + LAtt.FileName + '"')
        else
          AddHeader('Content-Type', 'application/octet-stream; name="' + LAtt.FileName + '"');

        AddHeader('Content-Transfer-Encoding', 'base64');
        AddHeader('Content-Disposition', 'attachment; filename="' + LAtt.FileName + '"');
        LPart.Add('');
        LPart.Add(EncodeBase64Folded(LAtt.ContentBytes));
      end;
      // Fechar Mixed
      LPart.Add('');
      LPart.Add('--' + LBoundaryMixed + '--');
    end
    else if LHasText and LHasHTML and not LHasInline then
    begin
      // Fechar Alternative
      LPart.Add('');
      LPart.Add('--' + LBoundaryAlt + '--');
    end;

    // Junta tudo com CRLF (padrão SMTP/RFC 822)
    Result := LPart.Text;
  finally
    LPart.Free;
  end;
end;

{function TEmailReaderService.BuildEmlContent(const AEmail: TEmailMessage): string;
var
  LBoundary, LLine, LFileName: string;
  LPart: TStringList;
  I: Integer;
  LAtt: TEmailAttachment;
begin
  LBoundary := GenerateBoundary;
  LPart := TStringList.Create;
  try
    // ============================================================
    // CABEÇALHOS PRINCIPAIS DO E-MAIL
    // ============================================================
    LPart.Add('From: "' + AEmail.FromName.Trim + '" <' + AEmail.FromEmail.Trim + '>');
    LPart.Add('To: ' + string.Join(', ', AEmail.ToList).Trim);
    if Length(AEmail.CcList) > 0 then
      LPart.Add('Cc: ' + string.Join(', ', AEmail.CcList).Trim);
    LPart.Add('Subject: ' + AEmail.Subject.Trim);
    LPart.Add('Date: ' + DateToISO8601(AEmail.ReceivedAt, True));
    LPart.Add('MIME-Version: 1.0');
    LPart.Add('Message-ID: <' + AEmail.Id.Trim + '@generated.local>');

    // Se tiver anexos, usamos multipart/mixed
    // Se não tiver, poderíamos usar apenas text/html ou text/plain
    if Length(AEmail.Attachments) > 0 then
    begin
      LPart.Add('Content-Type: multipart/mixed; boundary="' + LBoundary.Trim + '"');
      LPart.Add('');
      LPart.Add('This is a multi-part message in MIME format.');
      LPart.Add('');
    end;

    // ============================================================
    // PARTE 1: CORPO DO E-MAIL (HTML ou Texto)
    // ============================================================
    if Length(AEmail.Attachments) > 0 then
      LPart.Add('--' + LBoundary.Trim); // Abre a primeira parte

    if AEmail.BodyHTML.Trim <> '' then
    begin
      LPart.Add('Content-Type: text/html; charset="utf-8"');
      LPart.Add('Content-Transfer-Encoding: 8bit');
      LPart.Add('');
      LPart.Add(AEmail.BodyHTML.Trim);
    end
    else
    begin
      LPart.Add('Content-Type: text/plain; charset="utf-8"');
      LPart.Add('Content-Transfer-Encoding: 8bit');
      LPart.Add('');
      LPart.Add(AEmail.BodyText.Trim);
    end;

    // ============================================================
    // PARTES SEGUINTES: ANEXOS
    // ============================================================
    for I := 0 to High(AEmail.Attachments) do
    begin
      LAtt := AEmail.Attachments[I];
      LFileName := LAtt.Name.Trim;

      LPart.Add(''); // Linha em branco antes do próximo boundary
      LPart.Add('--' + LBoundary.Trim);

      // Define o Content-Type com base no ContentType original ou na extensão
      if LAtt.ContentType.Trim <> '' then
        LLine := 'Content-Type: ' + LAtt.ContentType.Trim + '; name="' + LFileName.Trim + '"'
      else
        LLine := 'Content-Type: application/octet-stream; name="' + LFileName.Trim + '"';
      LPart.Add(LLine.Trim);

      // Filename (para clientes antigos)
      LPart.Add('Content-Type: ' + LAtt.ContentType.Trim);
      LPart.Add('X-Attachment-Id: att' + IntToStr(I).Trim);

      // Content-Disposition: inline ou attachment
      if LAtt.IsInline then
        LPart.Add('Content-Disposition: inline; filename="' + LFileName.Trim + '"')
      else
        LPart.Add('Content-Disposition: attachment; filename="' + LFileName.Trim + '"');

      LPart.Add('Content-Transfer-Encoding: base64');
      LPart.Add(''); // Linha em branco antes do conteúdo

      // Conteúdo em Base64 (já com quebras de linha a cada 76 chars)
      LPart.Add(EncodeBase64Folded(LAtt.ContentBytes).Trim);
    end;

    // ============================================================
    // FECHAMENTO: Boundary final
    // ============================================================
    if Length(AEmail.Attachments) > 0 then
    begin
      LPart.Add('');
      LPart.Add('--' + LBoundary.Trim + '--');
    end;

    // Junta tudo com CRLF (padrão SMTP/RFC 822)
    Result := LPart.Text.Trim;
  finally
    LPart.Free;
  end;
end;}

procedure TEmailReaderService.ConfigureAuthIMAP(AIMAP: TIdIMAP4; AUserPass: TIdUserPassProvider; AConfig: TEmailConfig);
var
  LSASL: TIdSASLUserPass;
begin
  AIMAP.SASLMechanisms.Clear;

  // 1. O Provedor Central é a "Fonte da Verdade"
  // No IMAP/POP3, o username costuma ser o e-mail. Usamos SMTPUser ou FromEmail como fallback.
  AUserPass.Username := AConfig.SMTPUser.Trim;
  if AUserPass.Username = '' then
    AUserPass.Username := AConfig.FromEmail.Trim;

  if AConfig.OAuthMethod = omTraditional then
  begin
    AUserPass.Password := AConfig.SMTPPass.Trim;

    // Mecanismos Tradicionais
    LSASL := TIdSASLPlain.Create(AIMAP);
    LSASL.UserPassProvider := AUserPass;
    AIMAP.SASLMechanisms.Add.SASL := LSASL;

    // Opcional: Adicionar Login para compatibilidade com servidores mais antigos
    LSASL := TIdSASLLogin.Create(AIMAP);
    LSASL.UserPassProvider := AUserPass;
    AIMAP.SASLMechanisms.Add.SASL := LSASL;
  end
  else
  begin
    // 2. A Sacada de Mestre: O Token vira a "Senha" no Provedor.
    AUserPass.Password := FCurrentToken.AccessToken.Trim;

    LSASL := TIdSASLXOAuth2.Create(AIMAP);
    LSASL.UserPassProvider := AUserPass;
    AIMAP.SASLMechanisms.Add.SASL := LSASL;
  end;

  // 3. Força o uso da camada SASL no IMAP (Enum do IdIMAP4.pas)
  AIMAP.AuthType := iatSASL;
end;

procedure TEmailReaderService.ConfigureAuthPOP3(APOP3: TIdPOP3; AUserPass: TIdUserPassProvider; AConfig: TEmailConfig);
var
  LSASL: TIdSASLUserPass;
begin
  APOP3.SASLMechanisms.Clear;

  AUserPass.Username := AConfig.SMTPUser.Trim;
  if AUserPass.Username = '' then
    AUserPass.Username := AConfig.FromEmail.Trim;

  if AConfig.OAuthMethod = omTraditional then
  begin
    AUserPass.Password := AConfig.SMTPPass.Trim;

    LSASL := TIdSASLPlain.Create(APOP3);
    LSASL.UserPassProvider := AUserPass;
    APOP3.SASLMechanisms.Add.SASL := LSASL;

    LSASL := TIdSASLLogin.Create(APOP3);
    LSASL.UserPassProvider := AUserPass;
    APOP3.SASLMechanisms.Add.SASL := LSASL;
  end
  else
  begin
    AUserPass.Password := FCurrentToken.AccessToken.Trim;

    LSASL := TIdSASLXOAuth2.Create(APOP3);
    LSASL.UserPassProvider := AUserPass;
    APOP3.SASLMechanisms.Add.SASL := LSASL;
  end;

  // Força o uso da camada SASL no POP3 (Enum do IdPOP3.pas)
  APOP3.AuthType := patSASL;
end;

end.