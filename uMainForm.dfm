object MainForm: TMainForm
  Left = 0
  Top = 0
  Caption = 'Arquitetura de Envio de E-mail e OAuth2 (Indy 10.6.3.14)'
  ClientHeight = 666
  ClientWidth = 1463
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 15
  object GroupBox1: TGroupBox
    Left = 8
    Top = 8
    Width = 348
    Height = 87
    Caption = 'Destinat'#225'rio'
    TabOrder = 0
    object LblToEmail: TLabel
      Left = 16
      Top = 24
      Width = 37
      Height = 15
      Caption = 'E-mail:'
    end
    object LblToName: TLabel
      Left = 16
      Top = 53
      Width = 36
      Height = 15
      Caption = 'Nome:'
    end
    object edtToEmail: TEdit
      Left = 80
      Top = 21
      Width = 250
      Height = 23
      TabOrder = 0
    end
    object edtToName: TEdit
      Left = 80
      Top = 50
      Width = 250
      Height = 23
      TabOrder = 1
    end
  end
  object GroupBox2: TGroupBox
    Left = 8
    Top = 101
    Width = 350
    Height = 265
    Caption = 'Configura'#231#245'es do E-Mail'
    TabOrder = 1
    object LblFromEmail: TLabel
      Left = 16
      Top = 24
      Width = 37
      Height = 15
      Caption = 'E-mail:'
    end
    object LblFromName: TLabel
      Left = 16
      Top = 51
      Width = 36
      Height = 15
      Caption = 'Nome:'
    end
    object LblSMTPHost: TLabel
      Left = 16
      Top = 78
      Width = 28
      Height = 15
      Caption = 'Host:'
    end
    object LblSMTPPort: TLabel
      Left = 16
      Top = 105
      Width = 31
      Height = 15
      Caption = 'Porta:'
    end
    object LblSMTPUser: TLabel
      Left = 16
      Top = 132
      Width = 43
      Height = 15
      Caption = 'Usu'#225'rio:'
    end
    object LblSMTPPass: TLabel
      Left = 16
      Top = 159
      Width = 35
      Height = 15
      Caption = 'Senha:'
    end
    object LblIMAP: TLabel
      Left = 16
      Top = 186
      Width = 32
      Height = 15
      Caption = 'IMAP:'
    end
    object LblPOP: TLabel
      Left = 16
      Top = 213
      Width = 26
      Height = 15
      Caption = 'POP:'
    end
    object LblPOPPort: TLabel
      Left = 72
      Top = 240
      Width = 57
      Height = 15
      Caption = 'Porta POP:'
    end
    object LblIMAPPort: TLabel
      Left = 201
      Top = 240
      Width = 63
      Height = 15
      Caption = 'Porta IMAP:'
    end
    object edtFromEmail: TEdit
      Left = 100
      Top = 21
      Width = 230
      Height = 23
      TabOrder = 0
    end
    object edtFromName: TEdit
      Left = 100
      Top = 48
      Width = 230
      Height = 23
      TabOrder = 1
    end
    object edtSMTPHost: TEdit
      Left = 100
      Top = 75
      Width = 230
      Height = 23
      TabOrder = 2
    end
    object edtSMTPPort: TEdit
      Left = 100
      Top = 102
      Width = 60
      Height = 23
      TabOrder = 3
    end
    object edtSMTPUser: TEdit
      Left = 100
      Top = 129
      Width = 230
      Height = 23
      TabOrder = 4
    end
    object edtSMTPPass: TEdit
      Left = 100
      Top = 156
      Width = 230
      Height = 23
      TabOrder = 5
    end
    object edtIMAPHost: TEdit
      Left = 100
      Top = 183
      Width = 230
      Height = 23
      TabOrder = 6
    end
    object edtPOPHost: TEdit
      Left = 100
      Top = 210
      Width = 230
      Height = 23
      TabOrder = 7
    end
    object edtPOPPort: TEdit
      Left = 135
      Top = 237
      Width = 60
      Height = 23
      TabOrder = 8
    end
    object edtIMAPPort: TEdit
      Left = 270
      Top = 237
      Width = 60
      Height = 23
      TabOrder = 9
    end
  end
  object GroupBox3: TGroupBox
    Left = 8
    Top = 372
    Width = 350
    Height = 280
    Caption = 'M'#233'todo de Autentica'#231#227'o'
    TabOrder = 2
    object rgMethods: TRadioGroup
      Left = 10
      Top = 24
      Width = 330
      Height = 245
      TabOrder = 0
    end
  end
  object GroupBox4: TGroupBox
    Left = 364
    Top = 8
    Width = 620
    Height = 265
    Caption = 'Configura'#231#245'es OAuth2'
    TabOrder = 3
    object LblAuthURL: TLabel
      Left = 16
      Top = 32
      Width = 53
      Height = 15
      Caption = 'Auth URL:'
    end
    object LblTokenURL: TLabel
      Left = 16
      Top = 64
      Width = 59
      Height = 15
      Caption = 'Token URL:'
    end
    object LblDeviceURL: TLabel
      Left = 16
      Top = 96
      Width = 62
      Height = 15
      Caption = 'Device URL:'
    end
    object LblClientID: TLabel
      Left = 16
      Top = 128
      Width = 48
      Height = 15
      Caption = 'Client ID:'
    end
    object LblClientSecret: TLabel
      Left = 16
      Top = 160
      Width = 69
      Height = 15
      Caption = 'Client Secret:'
    end
    object LblRedirectURI: TLabel
      Left = 16
      Top = 192
      Width = 67
      Height = 15
      Caption = 'Redirect URI:'
    end
    object LblScope: TLabel
      Left = 16
      Top = 224
      Width = 35
      Height = 15
      Caption = 'Scope:'
    end
    object edtAuthorizeURL: TEdit
      Left = 120
      Top = 29
      Width = 480
      Height = 23
      TabOrder = 0
    end
    object edtTokenURL: TEdit
      Left = 120
      Top = 61
      Width = 480
      Height = 23
      TabOrder = 1
    end
    object edtDeviceURL: TEdit
      Left = 120
      Top = 93
      Width = 480
      Height = 23
      TabOrder = 2
    end
    object edtClientId: TEdit
      Left = 120
      Top = 125
      Width = 480
      Height = 23
      TabOrder = 3
    end
    object edtClientSecret: TEdit
      Left = 120
      Top = 157
      Width = 480
      Height = 23
      TabOrder = 4
    end
    object edtRedirectURI: TEdit
      Left = 120
      Top = 189
      Width = 480
      Height = 23
      TabOrder = 5
    end
    object edtScope: TEdit
      Left = 120
      Top = 221
      Width = 480
      Height = 23
      TabOrder = 6
    end
  end
  object GroupBox5: TGroupBox
    Left = 364
    Top = 288
    Width = 300
    Height = 140
    Caption = 'Seguran'#231'a'
    TabOrder = 4
    object LblSSLType: TLabel
      Left = 16
      Top = 96
      Width = 49
      Height = 15
      Caption = 'SSL Type:'
    end
    object rgSecurity: TRadioGroup
      Left = 16
      Top = 24
      Width = 265
      Height = 50
      Caption = 'Modo de Conex'#227'o'
      Columns = 2
      Items.Strings = (
        'SSL / TLS'
        'STARTTLS')
      TabOrder = 0
    end
    object cbSSLType: TComboBox
      Left = 120
      Top = 93
      Width = 161
      Height = 23
      TabOrder = 1
    end
  end
  object GroupBox6: TGroupBox
    Left = 670
    Top = 288
    Width = 305
    Height = 140
    Caption = 'A'#231#245'es e Persist'#234'ncia'
    TabOrder = 5
    object btnSave: TButton
      Left = 16
      Top = 32
      Width = 130
      Height = 35
      Caption = 'Salvar Configura'#231#245'es'
      TabOrder = 0
      OnClick = btnSaveClick
    end
    object btnLoad: TButton
      Left = 152
      Top = 32
      Width = 138
      Height = 35
      Caption = 'Carregar Configura'#231#245'es'
      TabOrder = 1
      OnClick = btnLoadClick
    end
    object btnSend: TButton
      Left = 16
      Top = 88
      Width = 130
      Height = 40
      Caption = 'ENVIAR E-MAIL'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -14
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 2
      OnClick = btnSendClick
    end
    object btnReadEmails: TButton
      Left = 152
      Top = 88
      Width = 138
      Height = 40
      Caption = 'LER E-MAIL'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -14
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 3
      OnClick = btnReadEmailsClick
    end
  end
  object GroupBox7: TGroupBox
    Left = 364
    Top = 438
    Width = 620
    Height = 206
    Caption = 'Logs de Execu'#231#227'o e Debug'
    TabOrder = 6
    object mmoLog: TMemo
      Left = 10
      Top = 24
      Width = 600
      Height = 169
      Font.Charset = ANSI_CHARSET
      Font.Color = clWindowText
      Font.Height = -11
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ScrollBars = ssBoth
      TabOrder = 0
    end
  end
  object GroupBox8: TGroupBox
    Left = 990
    Top = 8
    Width = 435
    Height = 441
    Caption = 'Mensagem'
    TabOrder = 7
    object LblSubject: TLabel
      Left = 20
      Top = 32
      Width = 46
      Height = 15
      Caption = 'Assunto:'
    end
    object LblContentType: TLabel
      Left = 20
      Top = 64
      Width = 76
      Height = 15
      Caption = 'Content-Type:'
    end
    object LblCorpo: TLabel
      Left = 20
      Top = 96
      Width = 36
      Height = 15
      Caption = 'Corpo:'
    end
    object edtAssunto: TEdit
      Left = 120
      Top = 29
      Width = 297
      Height = 23
      TabOrder = 0
    end
    object edtContentType: TEdit
      Left = 120
      Top = 61
      Width = 297
      Height = 23
      TabOrder = 1
      Text = 'text/plain; charset=utf-8'
    end
    object mmoCorpo: TMemo
      Left = 62
      Top = 98
      Width = 355
      Height = 147
      ScrollBars = ssBoth
      TabOrder = 2
    end
    object CheckListBoxFiles: TCheckListBox
      Left = 62
      Top = 282
      Width = 355
      Height = 138
      ItemHeight = 17
      TabOrder = 3
    end
    object btArquivos: TButton
      Left = 62
      Top = 251
      Width = 355
      Height = 25
      Caption = 'ARQUIVOS'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -14
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 4
      OnClick = btArquivosClick
    end
  end
  object OpenDialog1: TOpenDialog
    Options = [ofShowHelp, ofAllowMultiSelect, ofExtensionDifferent, ofEnableSizing, ofForceShowHidden]
    Left = 1016
    Top = 264
  end
end
