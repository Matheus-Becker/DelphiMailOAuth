program OAuthVibe;

uses
  Vcl.Forms,
  uConfigService in 'uConfigService.pas',
  uEmailService in 'uEmailService.pas',
  uIdLogMemo in 'uIdLogMemo.pas',
  uOAuthService in 'uOAuthService.pas',
  uOAuthTypes in 'uOAuthTypes.pas',
  uMainForm in 'uMainForm.pas' {MainForm},
  uEmailReaderService in 'ReadEmails\uEmailReaderService.pas',
  uEmailTypes in 'ReadEmails\uEmailTypes.pas',
  uEmailReaderForm in 'ReadEmails\uEmailReaderForm.pas' {EmailReaderForm};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TMainForm, MainForm);
  Application.CreateForm(TEmailReaderForm, EmailReaderForm);
  Application.Run;
end.
