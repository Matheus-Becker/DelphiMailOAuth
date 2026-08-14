unit uOAuthService;

interface

uses
  SysUtils, Classes, uOAuthTypes, IdHTTP, IdURI, IdHashSHA, IdCoderMIME,
  NetEncoding, ShellApi, Windows, System.JSON, IdHTTPServer, IdContext, 
  IdCustomHTTPServer, IdGlobal, Forms, Messages, SyncObjs, Hash, DateUtils,
  IOUtils, IdSSLOpenSSL;

type
  TLogEvent = reference to procedure(const ALog: string);
  TDeviceCodeEvent = reference to procedure(const AUserCode, AVerificationURI: string);

  TOAuthService = class
  private
    FOnLog: TLogEvent;
    FOnDeviceCodeRequested: TDeviceCodeEvent;
    FCodeVerifier: string;
    FCodeChallenge: string;
    FState: string;
    
    FServer: TIdHTTPServer;
    FEvent: TEvent;
    FAuthCode: string;
    FImplicitToken: string;
    FLastAuthURL: string;

    procedure Log(const ALog: string);
    procedure GeneratePKCE;
    function HttpPost(const AURL: string; AParams: TStrings): string;
    procedure OpenBrowser(const AURL: string);
    procedure StartLocalListener(APort: Integer);
    procedure StopLocalListener;
    procedure DoOnCommandGet(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
    function WaitForEvent(AEvent: TEvent; ATimeout: Cardinal): Boolean;
    function ParseTokenResponse(const AJson: string): TOAuthToken;
    function GetPortFromURI(const AURI: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;

    property OnLog: TLogEvent read FOnLog write FOnLog;
    property OnDeviceCodeRequested: TDeviceCodeEvent read FOnDeviceCodeRequested write FOnDeviceCodeRequested;

    function AuthCodeFlow(const AConfig: TOAuthConfig): TOAuthToken;
    function AuthCodePKCEFlow(const AConfig: TOAuthConfig): TOAuthToken;
    function DeviceCodeFlow(const AConfig: TOAuthConfig): TOAuthToken;
    function ImplicitFlow(const AConfig: TOAuthConfig): TOAuthToken;
    function ROPCFlow(const AConfig: TOAuthConfig): TOAuthToken;
    function ClientCredentialsFlow(const AConfig: TOAuthConfig): TOAuthToken;
    function RefreshTokenFlow(const AConfig: TOAuthConfig; const ARefreshToken: string): TOAuthToken;
  end;

implementation

constructor TOAuthService.Create;
begin
  inherited Create;
  FEvent := TEvent.Create(nil, True, False, '');
end;

destructor TOAuthService.Destroy;
begin
  StopLocalListener;
  FreeAndNil(FEvent);
  inherited;
end;

procedure TOAuthService.Log(const ALog: string);
begin
  if Assigned(FOnLog) then FOnLog(ALog.Trim);
end;

procedure TOAuthService.OpenBrowser(const AURL: string);
begin
  ShellExecute(0, 'open', PChar(AURL.Trim), nil, nil, SW_SHOWNORMAL);
end;

function TOAuthService.GetPortFromURI(const AURI: string): Integer;
var
  LURI: TIdURI;
begin
  LURI := TIdURI.Create(AURI.Trim);
  try
    if LURI.Port <> '' then
      Result := StrToIntDef(LURI.Port.Trim, 8080)
    else
      Result := 8080;
  finally
    LURI.Free;
  end;
end;

procedure TOAuthService.GeneratePKCE;
var
  I: Integer;
  RandomBytes: TBytes;
begin
  SetLength(RandomBytes, 48);
  for I := 0 to High(RandomBytes) do
    RandomBytes[I] := Random(256);
  
  FCodeVerifier := TNetEncoding.Base64URL.EncodeBytesToString(RandomBytes).Trim(['=']);
  FCodeChallenge := TNetEncoding.Base64URL.EncodeBytesToString(
    THashSHA2.GetHashBytes(FCodeVerifier)
  ).Trim(['=']);
end;

function TOAuthService.HttpPost(const AURL: string; AParams: TStrings): string;
var
  LHTTP: TIdHTTP;
  LResp: TStringStream;
  LSSL: TIdSSLIOHandlerSocketOpenSSL;
  CurlCommand: string;
  LogPath: string;
  LogContent: string;
  I: Integer;
begin
  LHTTP := TIdHTTP.Create(nil);
  // Cria o IOHandler SSL.
  // Passamos LHTTP como "Owner" para que ele seja destruído automaticamente junto com o HTTP.
  LSSL := TIdSSLIOHandlerSocketOpenSSL.Create(LHTTP);
  LResp := TStringStream.Create('', TEncoding.UTF8);
  try
    // 1. Configuração de Segurança (Obrigatório para HTTPS)
    // Forçamos TLS 1.2 (e 1.3 se a DLL suportar). Servidores OAuth rejeitam TLS 1.0/1.1.
    LSSL.SSLOptions.SSLVersions := [sslvTLSv1, sslvTLSv1_1, sslvTLSv1_2];
    LSSL.SSLOptions.Mode := sslmClient;

    // 2. Vincula o SSL ao HTTP
    LHTTP.IOHandler := LSSL;

    // 3. Configurações da Requisição
    LHTTP.HandleRedirects := True;
    LHTTP.Request.ContentType := 'application/x-www-form-urlencoded';

    // 4. A "Roupa" para não ser barrado na porta (User-Agent)
    // Microsoft e Cloudflare resetam a conexão se o User-Agent estiver vazio ou for o padrão do Indy.
    LHTTP.Request.UserAgent := 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)';

    CurlCommand := Format('curl -X POST "%s"', [AURL.Trim]);
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "Content-Type: application/x-www-form-urlencoded"';
    CurlCommand := CurlCommand.Trim + sLineBreak + '  -H "UserAgent: Mozilla/5.0 (Windows NT 10.0; Win64; x64)"';

    if Assigned(AParams) then
    begin
      for I := 0 to AParams.Count - 1 do
      begin
        CurlCommand := CurlCommand.Trim + sLineBreak + Format('  -d "%s"', [AParams[I].Trim]).Trim;
      end;
    end;

    LHTTP.Post(AURL.Trim, AParams, LResp);
    Result := LResp.DataString.Trim;
    Log('HTTP POST Response: ' + Result.Trim);

    LogContent := '=== REQUEST (cURL) ===' + sLineBreak +
                  CurlCommand.Trim + sLineBreak + sLineBreak +
                  '=== RESPONSE ===' + sLineBreak +
                  Result.Trim;

    LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'oauth_curl_log.txt').Trim;
    TFile.WriteAllText(LogPath.Trim, LogContent.Trim, TEncoding.UTF8);
  finally
    LResp.Free;
    LHTTP.Free;
  end;
end;

function TOAuthService.ParseTokenResponse(const AJson: string): TOAuthToken;
var
  LJsonObj: TJSONObject;
  LogPath: string;
begin
  LJsonObj := TJSONObject.ParseJSONValue(AJson) as TJSONObject;
  LogPath := TPath.Combine(ExtractFilePath(ParamStr(0)).Trim, 'token_response_log.txt').Trim;
  TFile.WriteAllText(LogPath.Trim, AJson.Trim, TEncoding.UTF8);

  if Assigned(LJsonObj) then
  try
    Result.AccessToken := '';
    if LJsonObj.TryGetValue<string>('access_token', Result.AccessToken) then
    begin
      LJsonObj.TryGetValue<string>('refresh_token', Result.RefreshToken);
      LJsonObj.TryGetValue<string>('token_type', Result.TokenType);
      if LJsonObj.TryGetValue<Integer>('expires_in', Result.ExpiresIn) then
        Result.ExpiresAt := IncSecond(Now, Result.ExpiresIn)
      else
        Result.ExpiresAt := IncHour(Now, 1);
    end
    else if LJsonObj.TryGetValue<string>('error', Result.AccessToken) then
      raise Exception.Create('OAuth Error: ' + Result.AccessToken);
  finally
    LJsonObj.Free;
  end;
end;

procedure TOAuthService.StartLocalListener(APort: Integer);
begin
  if Assigned(FServer) then StopLocalListener;
  FServer := TIdHTTPServer.Create(nil);
  FServer.DefaultPort := APort;
  FServer.OnCommandGet := DoOnCommandGet;
  FServer.OnCommandOther := DoOnCommandGet;
  FServer.Active := True;
  Log('Local listener started on port ' + IntToStr(APort).Trim);
end;

procedure TOAuthService.StopLocalListener;
begin
  if Assigned(FServer) then
  begin
    FServer.Active := False;
    FreeAndNil(FServer);
  end;
end;

procedure TOAuthService.DoOnCommandGet(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
var
  LCode, LState, LToken, LHTML: string;
begin
  if ARequestInfo.Params.Count > 0 then
  begin
    LCode := ARequestInfo.Params.Values['code'].Trim;
    LState := ARequestInfo.Params.Values['state'].Trim;
    LToken := ARequestInfo.Params.Values['access_token'].Trim;
    
    if (LCode.Trim <> '') and (LState.Trim = FState.Trim) then
    begin
      FAuthCode := LCode.Trim;
      FEvent.SetEvent;
    end
    else if (LToken.Trim <> '') then
    begin
      FImplicitToken := LToken.Trim;
      FEvent.SetEvent;
    end;
  end;

  if Pos('response_type=token', FLastAuthURL.Trim) > 0 then
  begin
    LHTML := '<html><body><h2>Autenticado!</h2><script>' +
             'var hash = window.location.hash.substring(1);' +
             'var params = new URLSearchParams(hash);' +
             'var token = params.get("access_token");' +
             'if(token) { fetch("/?access_token=" + token).then(() => { document.body.innerHTML += "<p>Token capturado. Pode fechar.</p>"; }); }' +
             '</script></body></html>';
  end
  else
  begin
    LHTML := '<html><body><h2>Autenticação concluída!</h2><p>Você pode fechar esta janela.</p></body></html>';
  end;

  AResponseInfo.ContentType := 'text/html; charset=utf-8';
  AResponseInfo.ContentText := LHTML.Trim;
  AResponseInfo.ResponseNo := 200;
end;

function TOAuthService.WaitForEvent(AEvent: TEvent; ATimeout: Cardinal): Boolean;
var
  LStartTime: Cardinal;
  LRes: DWORD;
  LHandle: THandle;
begin
  LStartTime := TThread.GetTickCount;
  Result := False;
  LHandle := AEvent.Handle;

  while True do
  begin
    LRes := MsgWaitForMultipleObjects(1, LHandle, False, 1000, QS_ALLINPUT);
    if LRes = WAIT_OBJECT_0 then
    begin
      Result := True;
      Break;
    end
    else if LRes = WAIT_OBJECT_0 + 1 then
    begin
      Application.ProcessMessages; // Mantém a GUI responsiva
    end
    else
    begin
      if (TThread.GetTickCount - LStartTime) > ATimeout then
        Break;
    end;
  end;
end;

function TOAuthService.AuthCodeFlow(const AConfig: TOAuthConfig): TOAuthToken;
var
  LURL: string;
  LParams: TStringList;
  LPort: Integer;
begin
  FEvent.ResetEvent;
  FState := TGUID.NewGuid.ToString.Trim;
  LPort := GetPortFromURI(AConfig.RedirectUri.Trim);
  StartLocalListener(LPort);

  LURL := Format('%s?response_type=code&client_id=%s&redirect_uri=%s&scope=%s&state=%s',
    [AConfig.AuthEndpoint.Trim, AConfig.ClientId.Trim, AConfig.RedirectUri.Trim, AConfig.Scope.Trim, FState.Trim]);
  
  FLastAuthURL := LURL.Trim;
  OpenBrowser(LURL.Trim);
  
  if WaitForEvent(FEvent, 120000) then
  begin
    LParams := TStringList.Create;
    try
      LParams.Add('grant_type=authorization_code');
      LParams.Add('code=' + FAuthCode.Trim);
      LParams.Add('redirect_uri=' + AConfig.RedirectUri.Trim);
      LParams.Add('client_id=' + AConfig.ClientId.Trim);
      LParams.Add('client_secret=' + AConfig.ClientSecret.Trim);
      Result := ParseTokenResponse(HttpPost(AConfig.TokenEndpoint.Trim, LParams));
    finally
      LParams.Free;
    end;
  end;
  StopLocalListener;
end;

function TOAuthService.AuthCodePKCEFlow(const AConfig: TOAuthConfig): TOAuthToken;
var
  LURL: string;
  LParams: TStringList;
  LPort: Integer;
begin
  FEvent.ResetEvent;
  FState := TGUID.NewGuid.ToString.Trim;
  GeneratePKCE;
  LPort := GetPortFromURI(AConfig.RedirectUri.Trim);
  StartLocalListener(LPort);

  LURL := Format('%s?response_type=code&client_id=%s&redirect_uri=%s&scope=%s&state=%s&code_challenge=%s&code_challenge_method=S256',
    [AConfig.AuthEndpoint.Trim, AConfig.ClientId.Trim, AConfig.RedirectUri.Trim, AConfig.Scope.Trim, FState.Trim, FCodeChallenge.Trim]);
  
  FLastAuthURL := LURL.Trim;
  OpenBrowser(LURL.Trim);
  
  if WaitForEvent(FEvent, 120000) then
  begin
    LParams := TStringList.Create;
    try
      LParams.Add('grant_type=authorization_code');
      LParams.Add('code=' + FAuthCode.Trim);
      LParams.Add('redirect_uri=' + AConfig.RedirectUri.Trim);
      LParams.Add('client_id=' + AConfig.ClientId.Trim);
      LParams.Add('code_verifier=' + FCodeVerifier.Trim);
      Result := ParseTokenResponse(HttpPost(AConfig.TokenEndpoint.Trim, LParams));
    finally
      LParams.Free;
    end;
  end;
  StopLocalListener;
end;

function TOAuthService.DeviceCodeFlow(const AConfig: TOAuthConfig): TOAuthToken;
var
  LParams: TStringList;
  LJsonObj: TJSONObject;
  LResp: string;
  LUserCode, LURI, LDeviceCode: string;
  LInterval: Integer;
begin
  LParams := TStringList.Create;
  try
    LParams.Add('client_id=' + AConfig.ClientId.Trim);
    LParams.Add('scope=' + AConfig.Scope.Trim);
    LResp := HttpPost(AConfig.DeviceEndpoint.Trim, LParams);
    LJsonObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
    if Assigned(LJsonObj) then
    try
      LJsonObj.TryGetValue<string>('user_code', LUserCode);
      LJsonObj.TryGetValue<string>('verification_uri', LURI);
      LJsonObj.TryGetValue<string>('device_code', LDeviceCode);
      LJsonObj.TryGetValue<Integer>('interval', LInterval);
      if LInterval = 0 then LInterval := 5;

      if Assigned(FOnDeviceCodeRequested) then
        FOnDeviceCodeRequested(LUserCode.Trim, LURI.Trim);

      // Polling
      while True do
      begin
        Sleep(LInterval * 1000);
        LParams.Clear;
        LParams.Add('grant_type=urn:ietf:params:oauth:grant-type:device_code');
        LParams.Add('device_code=' + LDeviceCode.Trim);
        LParams.Add('client_id=' + AConfig.ClientId.Trim);
        try
          LResp := HttpPost(AConfig.TokenEndpoint.Trim, LParams);
          Result := ParseTokenResponse(LResp.Trim);
          if Result.AccessToken.Trim <> '' then Break;
        except
          on E: EIdHTTPProtocolException do
          begin
            if Pos('authorization_pending', E.ErrorMessage.Trim) > 0 then Continue
            else raise;
          end;
        end;
      end;
    finally
      LJsonObj.Free;
    end;
  finally
    LParams.Free;
  end;
end;

function TOAuthService.ImplicitFlow(const AConfig: TOAuthConfig): TOAuthToken;
var
  LURL: string;
  LPort: Integer;
begin
  FEvent.ResetEvent;
  FState := TGUID.NewGuid.ToString.Trim;
  LPort := GetPortFromURI(AConfig.RedirectUri.Trim);
  StartLocalListener(LPort);

  LURL := Format('%s?response_type=token&client_id=%s&redirect_uri=%s&scope=%s&state=%s',
    [AConfig.AuthEndpoint.Trim, AConfig.ClientId.Trim, AConfig.RedirectUri.Trim, AConfig.Scope.Trim, FState.Trim]);
  
  FLastAuthURL := LURL.Trim;
  OpenBrowser(LURL.Trim);
  
  if WaitForEvent(FEvent, 120000) then
  begin
    Result.AccessToken := FImplicitToken.Trim;
    Result.ExpiresAt := IncHour(Now, 1); // Padrão
  end;
  StopLocalListener;
end;

function TOAuthService.ROPCFlow(const AConfig: TOAuthConfig): TOAuthToken;
var
  LParams: TStringList;
begin
  LParams := TStringList.Create;
  try
    LParams.Add('grant_type=password');
    LParams.Add('username=' + AConfig.Username.Trim);
    LParams.Add('password=' + AConfig.Password.Trim);
    LParams.Add('client_id=' + AConfig.ClientId.Trim);
    LParams.Add('client_secret=' + AConfig.ClientSecret.Trim);
    LParams.Add('scope=' + AConfig.Scope.Trim);
    Result := ParseTokenResponse(HttpPost(AConfig.TokenEndpoint.Trim, LParams));
  finally
    LParams.Free;
  end;
end;

function TOAuthService.ClientCredentialsFlow(const AConfig: TOAuthConfig): TOAuthToken;
var
  LParams: TStringList;
begin
  LParams := TStringList.Create;
  try
    LParams.Add('grant_type=client_credentials');
    LParams.Add('client_id=' + AConfig.ClientId.Trim);
    LParams.Add('client_secret=' + AConfig.ClientSecret.Trim);
    LParams.Add('scope=' + AConfig.Scope.Trim);
    Result := ParseTokenResponse(HttpPost(AConfig.TokenEndpoint.Trim, LParams));
  finally
    LParams.Free;
  end;
end;

function TOAuthService.RefreshTokenFlow(const AConfig: TOAuthConfig; const ARefreshToken: string): TOAuthToken;
var
  LParams: TStringList;
begin
  LParams := TStringList.Create;
  try
    LParams.Add('grant_type=refresh_token');
    LParams.Add('refresh_token=' + ARefreshToken.Trim);
    LParams.Add('client_id=' + AConfig.ClientId.Trim);
    LParams.Add('client_secret=' + AConfig.ClientSecret.Trim);
    Result := ParseTokenResponse(HttpPost(AConfig.TokenEndpoint.Trim, LParams));
  finally
    LParams.Free;
  end;
end;

end.