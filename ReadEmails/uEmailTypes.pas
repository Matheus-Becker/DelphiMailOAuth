unit uEmailTypes;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections;

type
  TEmailFolder = (efInbox, efSent, efDrafts, efTrash, efArchive, efOutbox, efSpam, efJunk, efCustom);

  // Mapeamento direto do TIdMessagePriority do Indy
  TEmailPriority = (epHighest, epHigh, epNormal, epLow, epLowest);

  TEmailAttachment = record
    Name: string;               // Nome exibido
    FileName: string;           // Nome real do arquivo
    ContentType: string;        // Ex: image/png, application/pdf
    Size: Integer;
    ContentBytes: TBytes;       // Conteúdo binário decodificado
    IsInline: Boolean;          // Se é inline (ex: imagem no corpo HTML)
    ContentID: string;          // ID para referência no HTML (ex: <image001>)
    ContentLocation: string;    // URL de localização (se houver)
    ContentDescription: string;
    CharSet: string;            // Charset (para anexos de texto)

    function IsImage: Boolean;
  end;

  TEmailMessage = record
    // Identificação
    Id: string;                 // ID único na API (Graph ID, IMAP UID)
    MessageId: string;          // Message-ID do cabeçalho RFC 822 (ex: <abc@host>)

    // Remetentes e Destinatários
    Subject: string;
    FromName: string;
    FromEmail: string;
    SenderEmail: string;        // Remetente real (se diferente do From - "Em nome de")
    ToList: TArray<string>;
    CcList: TArray<string>;
    BccList: TArray<string>;    // Cópia oculta
    ReplyToList: TArray<string>; // Responder para

    // Datas
    ReceivedAt: TDateTime;
    SentAt: TDateTime;          // Data original de envio (Date header)

    // Corpo
    BodyText: string;
    BodyHTML: string;
    CharSet: string;            // Charset original do corpo (ex: utf-8, iso-8859-1)

    // Status e Flags (Mapeamento de TIdMessageFlags do Indy)
    IsRead: Boolean;            // mfSeen
    IsFlagged: Boolean;         // mfFlagged (Importante/Sinalizado)
    IsAnswered: Boolean;        // mfAnswered
    IsDraft: Boolean;           // mfDraft

    // Metadados
    HasAttachments: Boolean;
    Priority: TEmailPriority;
    Organization: string;
    ReceiptRecipient: string;   // Confirmação de leitura

    // Threading (Agrupamento de conversas)
    References: string;         // Cadeia de Message-IDs
    InReplyTo: string;          // Message-ID da mensagem sendo respondida

    // Anexos
    Attachments: TArray<TEmailAttachment>;

    // Helpers
    function GetPreview(const ALength: Integer = 150): string;
    function IsBodyEmpty: Boolean;
    function HasInlineImages: Boolean;
  end;

  TEmailList = TArray<TEmailMessage>;

  TEmailReadProgress = reference to procedure(const ACurrent, ATotal: Integer; const AMsg: string);
  TEmailLogEvent = reference to procedure(const ALog: string);

implementation

{ TEmailAttachment }

function TEmailAttachment.IsImage: Boolean;
begin
  Result := ContentType.ToLower.StartsWith('image/');
end;

{function TEmailMessage.GetPreview(const ALength: Integer = 150): string;
begin
  Result := BodyText;
  Result := Result.Replace(#13#10, ' ').Replace(#10, ' ').Trim;
  if Length(Result.Trim) > ALength then
    Result := Copy(Result.Trim, 1, ALength).Trim + '...';
end;}

{ TEmailMessage }

function TEmailMessage.GetPreview(const ALength: Integer = 150): string;
var
  LText: string;
begin
  LText := BodyText;
  if LText.Trim.IsEmpty then
    LText := BodyHTML; // Fallback para HTML se não houver texto

  Result := LText.Replace(#13#10, ' ').Replace(#10, ' ').Replace('<br>', ' ').Replace('<BR>', ' ').Trim;
  // Remove tags HTML básicas para o preview
  while Result.Contains('<') and Result.Contains('>') do
  begin
    var LStart := Result.IndexOf('<');
    var LEnd := Result.IndexOf('>', LStart);
    if (LStart >= 0) and (LEnd > LStart) then
      Result := Result.Remove(LStart, LEnd - LStart + 1)
    else
      Break;
  end;

  Result := Result.Trim;
  if Length(Result) > ALength then
    Result := Copy(Result, 1, ALength).Trim + '...';
end;

function TEmailMessage.HasInlineImages: Boolean;
var
  LAtt: TEmailAttachment;
begin
  Result := False;
  for LAtt in Attachments do
    if LAtt.IsInline and (LAtt.ContentID <> '') then
      Exit(True);
end;

function TEmailMessage.IsBodyEmpty: Boolean;
begin
  Result := BodyText.Trim.IsEmpty and BodyHTML.Trim.IsEmpty;
end;

end.