object EmailReaderForm: TEmailReaderForm
  Left = 0
  Top = 0
  Caption = 'Leitor de E-mails'
  ClientHeight = 550
  ClientWidth = 916
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 13
  object Splitter: TSplitter
    Left = 0
    Top = 369
    Width = 916
    Height = 3
    Cursor = crVSplit
    Align = alBottom
    ExplicitTop = 41
    ExplicitWidth = 450
  end
  object PanelTop: TPanel
    Left = 0
    Top = 0
    Width = 916
    Height = 45
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    ExplicitWidth = 784
    object lblFolder: TLabel
      Left = 12
      Top = 14
      Width = 31
      Height = 13
      Caption = 'Pasta:'
    end
    object lblMax: TLabel
      Left = 407
      Top = 14
      Width = 24
      Height = 13
      Caption = 'Max:'
    end
    object lblOverrideFolder: TLabel
      Left = 237
      Top = 14
      Width = 26
      Height = 13
      Caption = 'Usar:'
    end
    object btnConnect: TButton
      Left = 740
      Top = 11
      Width = 85
      Height = 21
      Caption = 'Conectar'
      TabOrder = 3
      OnClick = btnConnectClick
    end
    object btnRefresh: TButton
      Left = 831
      Top = 11
      Width = 85
      Height = 21
      Caption = 'Atualizar'
      Enabled = False
      TabOrder = 2
      OnClick = btnRefreshClick
    end
    object cmbFolder: TComboBox
      Left = 51
      Top = 11
      Width = 180
      Height = 21
      Style = csDropDownList
      TabOrder = 0
    end
    object edtMaxCount: TEdit
      Left = 437
      Top = 11
      Width = 50
      Height = 21
      TabOrder = 1
      Text = '50'
    end
    object cmbMethod: TComboBox
      Left = 493
      Top = 11
      Width = 145
      Height = 21
      TabOrder = 4
      OnChange = cmbMethodChange
    end
    object btnListMailBoxes: TButton
      Left = 644
      Top = 11
      Width = 90
      Height = 22
      Caption = 'Listar Pastas'
      Enabled = False
      TabOrder = 5
      OnClick = btnListMailBoxesClick
    end
    object edtOverrideFolder: TEdit
      Left = 269
      Top = 11
      Width = 121
      Height = 21
      TabOrder = 6
    end
  end
  object ListViewEmails: TListView
    Left = 0
    Top = 45
    Width = 916
    Height = 324
    Align = alClient
    Columns = <>
    RowSelect = True
    TabOrder = 1
    ViewStyle = vsReport
    OnDblClick = ListViewEmailsDblClick
    OnSelectItem = ListViewEmailsSelectItem
    ExplicitWidth = 784
  end
  object StatusBar: TStatusBar
    Left = 0
    Top = 531
    Width = 916
    Height = 19
    Panels = <>
    SimplePanel = True
    SimpleText = 'Pronto.'
    ExplicitWidth = 784
  end
  object MemoPreview: TMemo
    Left = 0
    Top = 372
    Width = 916
    Height = 159
    Align = alBottom
    ReadOnly = True
    ScrollBars = ssVertical
    TabOrder = 3
    ExplicitWidth = 784
  end
end
