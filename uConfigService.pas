unit uConfigService;

interface

uses
  SysUtils, Classes, IniFiles, uOAuthTypes, uEmailService;

type
  TAppConfig = record
    EmailConfig: TEmailConfig;
  end;

  TConfigService = class
  public
    class procedure SaveToFile(const AFileName: string; const AConfig: TAppConfig);
    class procedure LoadFromFile(const AFileName: string; var AConfig: TAppConfig);
  end;

implementation

class procedure TConfigService.SaveToFile(const AFileName: string; const AConfig: TAppConfig);
var
  LIni: TIniFile;
begin
  LIni := TIniFile.Create(AFileName.Trim);
  try
    LIni.WriteString('SMTP', 'Host', AConfig.EmailConfig.SMTPHost.Trim);
    LIni.WriteInteger('SMTP', 'Port', AConfig.EmailConfig.SMTPPort);
    LIni.WriteString('SMTP', 'User', AConfig.EmailConfig.SMTPUser.Trim);
    LIni.WriteString('SMTP', 'Pass', AConfig.EmailConfig.SMTPPass.Trim);
    LIni.WriteString('SMTP', 'FromEmail', AConfig.EmailConfig.FromEmail.Trim);
    LIni.WriteString('SMTP', 'FromName', AConfig.EmailConfig.FromName.Trim);
    LIni.WriteString('SMTP', 'ToEmail', AConfig.EmailConfig.ToEmail.Trim);
    LIni.WriteString('SMTP', 'ToName', AConfig.EmailConfig.ToName.Trim);
    LIni.WriteInteger('SMTP', 'Security', Integer(AConfig.EmailConfig.SecurityType));
    LIni.WriteInteger('SMTP', 'SSLVersion', Integer(AConfig.EmailConfig.SSLVersion));

    LIni.WriteString('OAuth', 'AuthURL', AConfig.EmailConfig.OAuthConfig.AuthEndpoint.Trim);
    LIni.WriteString('OAuth', 'TokenURL', AConfig.EmailConfig.OAuthConfig.TokenEndpoint.Trim);
    LIni.WriteString('OAuth', 'DeviceURL', AConfig.EmailConfig.OAuthConfig.DeviceEndpoint.Trim);
    LIni.WriteString('OAuth', 'ClientId', AConfig.EmailConfig.OAuthConfig.ClientId.Trim);
    LIni.WriteString('OAuth', 'ClientSecret', AConfig.EmailConfig.OAuthConfig.ClientSecret.Trim);
    LIni.WriteString('OAuth', 'RedirectURI', AConfig.EmailConfig.OAuthConfig.RedirectUri.Trim);
    LIni.WriteString('OAuth', 'Scope', AConfig.EmailConfig.OAuthConfig.Scope.Trim);

    LIni.WriteString('IMAP', 'Host', AConfig.EmailConfig.IMAPHost.Trim);
    LIni.WriteInteger('IMAP', 'Port', AConfig.EmailConfig.IMAPPort);

    LIni.WriteString('POP', 'Host', AConfig.EmailConfig.POPHost.Trim);
    LIni.WriteInteger('POP', 'Port', AConfig.EmailConfig.POPPort);
  finally
    LIni.Free;
  end;
end;

class procedure TConfigService.LoadFromFile(const AFileName: string; var AConfig: TAppConfig);
var
  LIni: TIniFile;
begin
  LIni := TIniFile.Create(AFileName.Trim);
  try
    AConfig.EmailConfig.SMTPHost := LIni.ReadString('SMTP', 'Host', '').Trim;
    AConfig.EmailConfig.SMTPPort := LIni.ReadInteger('SMTP', 'Port', 0);
    AConfig.EmailConfig.SMTPUser := LIni.ReadString('SMTP', 'User', '').Trim;
    AConfig.EmailConfig.SMTPPass := LIni.ReadString('SMTP', 'Pass', '').Trim;
    AConfig.EmailConfig.FromEmail := LIni.ReadString('SMTP', 'FromEmail', '').Trim;
    AConfig.EmailConfig.FromName := LIni.ReadString('SMTP', 'FromName', '').Trim;
    AConfig.EmailConfig.ToEmail := LIni.ReadString('SMTP', 'ToEmail', '').Trim;
    AConfig.EmailConfig.ToName := LIni.ReadString('SMTP', 'ToName', '').Trim;
    AConfig.EmailConfig.SecurityType := TSecurityType(LIni.ReadInteger('SMTP', 'Security', 1));
    AConfig.EmailConfig.SSLVersion := TSSLVersion(LIni.ReadInteger('SMTP', 'SSLVersion', 5));

    AConfig.EmailConfig.OAuthConfig.AuthEndpoint := LIni.ReadString('OAuth', 'AuthURL', '').Trim;
    AConfig.EmailConfig.OAuthConfig.TokenEndpoint := LIni.ReadString('OAuth', 'TokenURL', '').Trim;
    AConfig.EmailConfig.OAuthConfig.DeviceEndpoint := LIni.ReadString('OAuth', 'DeviceURL', '').Trim;
    AConfig.EmailConfig.OAuthConfig.ClientId := LIni.ReadString('OAuth', 'ClientId', '').Trim;
    AConfig.EmailConfig.OAuthConfig.ClientSecret := LIni.ReadString('OAuth', 'ClientSecret', '').Trim;
    AConfig.EmailConfig.OAuthConfig.RedirectUri := LIni.ReadString('OAuth', 'RedirectURI', '').Trim;
    AConfig.EmailConfig.OAuthConfig.Scope := LIni.ReadString('OAuth', 'Scope', '').Trim;

    AConfig.EmailConfig.POPHost := LIni.ReadString('POP', 'Host', '').Trim;
    AConfig.EmailConfig.POPPort := LIni.ReadInteger('POP', 'Port', 0);
    AConfig.EmailConfig.IMAPHost := LIni.ReadString('IMAP', 'Host', '').Trim;
    AConfig.EmailConfig.IMAPPort := LIni.ReadInteger('IMAP', 'Port', 0);
  finally
    LIni.Free;
  end;
end;

end.