unit uOAuthTypes;

interface

uses
  SysUtils;

type
  TOAuthMethod = (
    omTraditional,      // Autenticação SMTP tradicional (Usuário/Senha)
    omAuthCode,         // Authorization Code
    omAuthCodePKCE,     // Authorization Code com PKCE
    omDeviceCode,       // Device Code Flow
    omImplicit,         // Implicit Flow
    omROPC,             // Resource Owner Password Credentials
    omClientCredentials,// Client Credentials
    omRefreshToken      // Refresh Token Flow
  );

  TOAuthConfig = record
    ClientId: string;
    ClientSecret: string;
    RedirectUri: string;
    AuthEndpoint: string;
    TokenEndpoint: string;
    DeviceEndpoint: string; // Necessário para Device Code Flow
    Scope: string;
    Username: string;       // Usado no ROPC
    Password: string;       // Usado no ROPC
  end;

  TOAuthToken = record
    AccessToken: string;
    RefreshToken: string;
    ExpiresIn: Integer;
    ExpiresAt: TDateTime;
    TokenType: string;
    function IsValid: Boolean;
  end;

implementation

function TOAuthToken.IsValid: Boolean;
begin
  Result := (AccessToken.Trim <> '') and (ExpiresAt > Now);
end;

end.