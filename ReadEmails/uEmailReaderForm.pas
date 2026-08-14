unit uEmailReaderForm;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, Vcl.Graphics, NetEncoding,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ComCtrls, ShellApi,
  Vcl.ExtCtrls, System.Generics.Collections, uEmailService, DateUtils, IOUtils,
  uEmailTypes, uEmailReaderService, uOAuthTypes;

type
  TEmailReaderForm = class(TForm)
    PanelTop: TPanel;
    btnConnect: TButton;
    btnRefresh: TButton;
    cmbFolder: TComboBox;
    lblFolder: TLabel;
    edtMaxCount: TEdit;
    lblMax: TLabel;
    ListViewEmails: TListView;
    StatusBar: TStatusBar;
    MemoPreview: TMemo;
    Splitter: TSplitter;
    cmbMethod: TComboBox;
    btnListMailBoxes: TButton;
    edtOverrideFolder: TEdit;
    lblOverrideFolder: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnConnectClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure ListViewEmailsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure cmbMethodChange(Sender: TObject);
    procedure ListViewEmailsDblClick(Sender: TObject);
    procedure btnListMailBoxesClick(Sender: TObject);
  private
    FReaderService: TEmailReaderService;
    FEmails: TEmailList;
    FConfig: TEmailConfig;

    procedure PopulateListView;
    procedure ServiceLog(const ALog: string);
    procedure ServiceProgress(const ACurrent, ATotal: Integer; const AMsg: string);
  public
    procedure LoadConfig(const AConfig: TEmailConfig);
  end;

var
  EmailReaderForm: TEmailReaderForm;

implementation

{$R *.dfm}

procedure TEmailReaderForm.FormCreate(Sender: TObject);
begin
  FReaderService := TEmailReaderService.Create;
  FReaderService.OnLog := ServiceLog;
  FReaderService.OnProgress := ServiceProgress;
  
  cmbFolder.Items.Add('Caixa de Entrada');
  cmbFolder.Items.Add('Itens Enviados');
  cmbFolder.Items.Add('Rascunhos');
  cmbFolder.Items.Add('Lixeira');
  cmbFolder.Items.Add('Arquivo');
  cmbFolder.Items.Add('Caixa de saída');
  cmbFolder.Items.Add('Spam');
  cmbFolder.Items.Add('Junk');
  cmbFolder.ItemIndex := 0;
  
  ListViewEmails.ViewStyle := vsReport;
  ListViewEmails.Columns.Add.Caption := 'Data';
  ListViewEmails.Columns.Add.Caption := 'De';
  ListViewEmails.Columns.Add.Caption := 'Assunto';
  ListViewEmails.Columns.Add.Caption := 'Lido';
  ListViewEmails.Columns[0].Width := 120;
  ListViewEmails.Columns[1].Width := 180;
  ListViewEmails.Columns[2].Width := 300;
  ListViewEmails.Columns[3].Width := 50;

  cmbMethod.Items.Add('Microsoft Graph API');
  cmbMethod.Items.Add('IMAP');
  cmbMethod.Items.Add('POP3');
  cmbMethod.ItemIndex := 0;
end;

procedure TEmailReaderForm.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FReaderService);
end;

procedure TEmailReaderForm.LoadConfig(const AConfig: TEmailConfig);
begin
  FConfig := AConfig;
end;

procedure TEmailReaderForm.btnConnectClick(Sender: TObject);
begin
  StatusBar.SimpleText := 'Autenticando...';
  try
    if FReaderService.Authenticate(FConfig) then
    begin
      StatusBar.SimpleText := 'Conectado! Clique em Atualizar.';
      btnRefresh.Enabled := True;
      btnListMailBoxes.Enabled := True;
    end
    else
      StatusBar.SimpleText := 'Falha na autenticação.';
  except
    on E: Exception do
      StatusBar.SimpleText := 'Erro: ' + E.Message.Trim;
  end;
end;

procedure TEmailReaderForm.btnListMailBoxesClick(Sender: TObject);
var
  PastasDisponiveis: TStringList;
begin
  if cmbMethod.ItemIndex = 0 then
    PastasDisponiveis := FReaderService.GetMailboxesGraph(FConfig) else
    PastasDisponiveis := FReaderService.GetMailBoxes(FConfig);

  if Assigned(PastasDisponiveis) then
    ShowMessage('Pastas disponíveis:'+sLineBreak+sLineBreak+PastasDisponiveis.Text.Trim) else
    ShowMessage('Nenhuma pasta disponível.');
end;

procedure TEmailReaderForm.btnRefreshClick(Sender: TObject);
var
  LFolder: TEmailFolder;
  LMaxCount: Integer;
  LMethod: TEmailReadMethod;
begin
  case cmbMethod.ItemIndex of
    0: LMethod := ermGraphAPI;
    1: LMethod := ermIMAP;
    2: LMethod := ermPOP3;
  end;

  case cmbFolder.ItemIndex of
    0: LFolder := efInbox;
    1: LFolder := efSent;
    2: LFolder := efDrafts;
    3: LFolder := efTrash;
    4: LFolder := efArchive;
    5: LFolder := efOutbox;
    6: LFolder := efSpam;
    7: LFolder := efJunk;
  else
    LFolder := efInbox;
  end;

  LMaxCount := StrToIntDef(edtMaxCount.Text, 50);

  StatusBar.SimpleText := 'Carregando e-mails...';
  try
    //FEmails := FReaderService.ReadEmails(FConfig, LFolder, LMaxCount);
    FEmails := FReaderService.ReadEmails(FConfig, LFolder, LMaxCount, LMethod, TRIM(edtOverrideFolder.Text));
    PopulateListView;
    StatusBar.SimpleText := Format('%d e-mails carregados.', [Length(FEmails)]).Trim;
  except
    on E: Exception do
      StatusBar.SimpleText := 'Erro: ' + E.Message.Trim;
  end;
end;

procedure TEmailReaderForm.cmbMethodChange(Sender: TObject);
begin
  If cmbMethod.ItemIndex in [1,2] then
  begin
    btnRefresh.Enabled := True;
    btnListMailBoxes.Enabled := True;
  end else
  begin
    btnRefresh.Enabled := False;
    btnListMailBoxes.Enabled := False;
  end;
end;

procedure TEmailReaderForm.PopulateListView;
var
  I: Integer;
  LItem: TListItem;
begin
  ListViewEmails.Items.Clear;
  
  for I := 0 to High(FEmails) do
  begin
    LItem := ListViewEmails.Items.Add;
    LItem.Caption := FormatDateTime('dd/mm/yyyy hh:nn', FEmails[I].ReceivedAt);
    LItem.SubItems.Add(FEmails[I].FromName.Trim + ' <' + FEmails[I].FromEmail.Trim + '>');
    LItem.SubItems.Add(FEmails[I].Subject.Trim);
    LItem.SubItems.Add(BoolToStr(FEmails[I].IsRead, True));
    LItem.Data := Pointer(I); // Índice para referência
  end;
end;

procedure TEmailReaderForm.ListViewEmailsDblClick(Sender: TObject);
var
  LIndex: Integer;
  LEmail: TEmailMessage;
  LEmlContent, LEmlPath: string;
begin
  if ListViewEmails.Selected = nil then Exit;

  LIndex := Integer(ListViewEmails.Selected.Data);
  if (LIndex < 0) or (LIndex >= Length(FEmails)) then Exit;

  LEmail := FEmails[LIndex];

  // Abordagem Profissional: Gerar .eml completo com Threading e Citações
  // O parâmetro "True" indica que é uma RESPOSTA (Reply)
  LEmlContent := FReaderService.BuildEmlContent(LEmail, True);

  // Salva em um arquivo temporário
  LEmlPath := TPath.Combine(TPath.GetTempPath, 'reply_' + LEmail.Id + '_' + FormatDateTime('yyyymmddhhnnss', Now) + '.eml');
  TFile.WriteAllText(LEmlPath, LEmlContent, TEncoding.UTF8);

  // O Windows aciona o cliente padrão (Outlook, Thunderbird, Mail)
  // já no modo "Responder", com o corpo original citado e os headers de thread configurados!
  ShellExecute(0, 'open', PChar(LEmlPath), nil, nil, SW_SHOWMAXIMIZED);
end;

//(Nota: Esta versão foca no corpo do texto/HTML. Se a mensagem possuir muitos anexos, gerá-los dentro do .eml exigiria a construção de uma estrutura MIME multipart/mixed com as fronteiras (boundaries) e bytes em Base64, o que é um pouco mais extenso).
{procedure TEmailReaderForm.ListViewEmailsDblClick(Sender: TObject);
var
  LIndex: Integer;
  LEmail: TEmailMessage;
  LEmlContent, LEmlPath: string;
begin
  if ListViewEmails.Selected = nil then Exit;

  LIndex := Integer(ListViewEmails.Selected.Data);
  if (LIndex < 0) or (LIndex >= Length(FEmails)) then Exit;

  LEmail := FEmails[LIndex];

  //ATENÇÃO!!!! NAO DAR .TRIM NAS STRINGS!!!
  // Monta o cabeçalho padrão (.eml)
  LEmlContent := 'From: "' + LEmail.FromName + '" <' + LEmail.FromEmail + '>' + #13#10;
  LEmlContent := LEmlContent + 'To: ' + string.Join(', ', LEmail.ToList) + #13#10;
  if Length(LEmail.CcList) > 0 then
    LEmlContent := LEmlContent + 'Cc: ' + string.Join(', ', LEmail.CcList) + #13#10;
  LEmlContent := LEmlContent + 'Subject: ' + LEmail.Subject + #13#10;
  LEmlContent := LEmlContent + 'Date: ' + DateToISO8601(LEmail.ReceivedAt, True) + #13#10;
  LEmlContent := LEmlContent + 'MIME-Version: 1.0' + #13#10;

  // Define o corpo (Prioriza HTML se existir)
  if LEmail.BodyHTML.Trim <> '' then
  begin
    LEmlContent := LEmlContent + 'Content-Type: text/html; charset="utf-8"' + #13#10#13#10;
    LEmlContent := LEmlContent + LEmail.BodyHTML;
  end
  else
  begin
    LEmlContent := LEmlContent + 'Content-Type: text/plain; charset="utf-8"' + #13#10#13#10;
    LEmlContent := LEmlContent + LEmail.BodyText;
  end;

  // Salva em um arquivo temporário na pasta Temp do Windows
  LEmlPath := TPath.Combine(TPath.GetTempPath, 'email_' + LEmail.Id + '.eml'); //da para colocar .html para abrir no browser ou um tedgebrowser
  TFile.WriteAllText(LEmlPath, LEmlContent, TEncoding.UTF8);

  // Abre com o programa padrão associado a .eml (Outlook, Thunderbird, Mail, etc.)
  ShellExecute(0, 'open', PChar(LEmlPath), nil, nil, SW_SHOWMAXIMIZED);
end;}

//Essa versão aqui ja traz pronto para responder
{procedure TEmailReaderForm.ListViewEmailsDblClick(Sender: TObject);
var
  LIndex: Integer;
  LEmail: TEmailMessage;
  LSubject, LBody, LURL: string;
begin
  if ListViewEmails.Selected = nil then Exit;

  LIndex := Integer(ListViewEmails.Selected.Data);
  if (LIndex < 0) or (LIndex >= Length(FEmails)) then Exit;

  LEmail := FEmails[LIndex];

  LSubject := 'Re: ' + LEmail.Subject;
  // Adiciona quebras de linha e cita o texto original
  LBody := #13#10#13#10 + '--- Mensagem Original ---' + #13#10 + LEmail.BodyText;

  // Monta a URL mailto: aplicando URL Encode nos parâmetros
  LURL := 'mailto:' + LEmail.FromEmail +
          '?subject=' + TNetEncoding.URL.Encode(LSubject) +
          '&body=' + TNetEncoding.URL.Encode(LBody);

  // O Windows aciona o cliente padrão na tela de "Nova Mensagem"
  ShellExecute(0, 'open', PChar(LURL), nil, nil, SW_SHOWMAXIMIZED);
end;}

//Essa versão aqui abre com anexos
{procedure TEmailReaderForm.ListViewEmailsDblClick(Sender: TObject);
var
  LIndex: Integer;
  LEmail: TEmailMessage;
  LEmlContent, LEmlPath: string;
begin
  if ListViewEmails.Selected = nil then Exit;

  LIndex := Integer(ListViewEmails.Selected.Data);
  if (LIndex < 0) or (LIndex >= Length(FEmails)) then Exit;

  LEmail := FEmails[LIndex];

  // Monta o conteúdo completo do .eml (com anexos!)
  LEmlContent := FReaderService.BuildEmlContent(LEmail);

  // Salva em um arquivo temporário na pasta Temp do Windows
  LEmlPath := TPath.Combine(TPath.GetTempPath,
                            'email_' + LEmail.Id + '_' + FormatDateTime('yyyymmddhhnnss', Now) + '.eml'); //da para colocar .html para abrir no browser ou um tedgebrowser
  TFile.WriteAllText(LEmlPath, LEmlContent, TEncoding.UTF8);

  // Abre com o programa padrão associado a .eml (Outlook, Thunderbird, Mail, etc.)
  ShellExecute(0, 'open', PChar(LEmlPath), nil, nil, SW_SHOWMAXIMIZED);
end;}


procedure TEmailReaderForm.ListViewEmailsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
var
  LIndex: Integer;
  LEmail: TEmailMessage;
begin
  if not Selected then Exit;

  LIndex := Integer(Item.Data);
  if (LIndex >= 0) and (LIndex < Length(FEmails)) then
  begin
    LEmail := FEmails[LIndex];
    MemoPreview.Lines.Clear;

    MemoPreview.Lines.Add('De: ' + LEmail.FromName + ' <' + LEmail.FromEmail + '>');
    if LEmail.SenderEmail <> '' then
      MemoPreview.Lines.Add('Enviado por: ' + LEmail.SenderEmail);

    MemoPreview.Lines.Add('Para: ' + string.Join('; ', LEmail.ToList));
    if Length(LEmail.CcList) > 0 then
      MemoPreview.Lines.Add('Cc: ' + string.Join('; ', LEmail.CcList));
    if Length(LEmail.BccList) > 0 then
      MemoPreview.Lines.Add('Bcc: ' + string.Join('; ', LEmail.BccList));

    if Length(LEmail.ReplyToList) > 0 then
      MemoPreview.Lines.Add('Responder Para: ' + string.Join('; ', LEmail.ReplyToList));

    MemoPreview.Lines.Add('Data: ' + FormatDateTime('dd/mm/yyyy hh:nn:ss', LEmail.SentAt));

    if LEmail.MessageId <> '' then
      MemoPreview.Lines.Add('Message-ID: ' + LEmail.MessageId);

    // Status visual
    var LStatus := '';
    if LEmail.IsRead then LStatus := LStatus + '[Lida] ' else LStatus := LStatus + '[Não Lida] ';
    if LEmail.IsFlagged then LStatus := LStatus + '[Sinalizada] ';
    if LEmail.IsAnswered then LStatus := LStatus + '[Respondida] ';

    case LEmail.Priority of
      epHighest, epHigh: LStatus := LStatus + '[Prioridade Alta] ';
      epLow, epLowest: LStatus := LStatus + '[Prioridade Baixa] ';
    end;

    MemoPreview.Lines.Add('Status: ' + LStatus.Trim);
    MemoPreview.Lines.Add('Assunto: ' + LEmail.Subject);
    MemoPreview.Lines.Add('');

    // Mostra o corpo (prioriza texto para preview rápido, mas poderia ser HTML num TEdgeBrowser)
    if LEmail.BodyText.Trim <> '' then
      MemoPreview.Lines.Add(LEmail.BodyText)
    else
      MemoPreview.Lines.Add(LEmail.BodyHTML); // Fallback

    if LEmail.HasAttachments then
    begin
      MemoPreview.Lines.Add('');
      MemoPreview.Lines.Add('--- ANEXOS (' + IntToStr(Length(LEmail.Attachments)) + ') ---');
      for var LAtt in LEmail.Attachments do
      begin
        var LType := 'Anexo';
        if LAtt.IsInline then LType := 'Inline';
        MemoPreview.Lines.Add(Format('[%s] %s (%s) - %d bytes', [LType, LAtt.FileName, LAtt.ContentType, LAtt.Size]));
      end;
    end;
  end;
end;

{procedure TEmailReaderForm.ListViewEmailsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
var
  LIndex: Integer;
begin
  if not Selected then Exit;

  LIndex := Integer(Item.Data);
  if (LIndex >= 0) and (LIndex < Length(FEmails)) then
  begin
    MemoPreview.Lines.Clear;
    MemoPreview.Lines.Add('De: ' + FEmails[LIndex].FromName.Trim + ' <' + FEmails[LIndex].FromEmail.Trim + '>');
    MemoPreview.Lines.Add('Para: ' + string.Join('; ', FEmails[LIndex].ToList));
    MemoPreview.Lines.Add('Data: ' + FormatDateTime('dd/mm/yyyy hh:nn:ss', FEmails[LIndex].ReceivedAt));
    MemoPreview.Lines.Add('Assunto: ' + FEmails[LIndex].Subject.Trim);
    MemoPreview.Lines.Add('');
    MemoPreview.Lines.Add(FEmails[LIndex].BodyText.Trim);
  end;
end;}

procedure TEmailReaderForm.ServiceLog(const ALog: string);
begin
  TThread.Queue(nil, procedure
  begin
    StatusBar.SimpleText := ALog;
  end);
end;

procedure TEmailReaderForm.ServiceProgress(const ACurrent, ATotal: Integer; const AMsg: string);
begin
  TThread.Queue(nil, procedure
  begin
    StatusBar.SimpleText := Format('Carregando %d/%d: %s', [ACurrent, ATotal, AMsg.Trim]).Trim;
  end);
end;

end.