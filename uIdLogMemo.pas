unit uIdLogMemo;

interface

uses
  Classes, IdLogBase, StdCtrls, SysUtils;

type
  TIdLogMemo = class(TIdLogBase)
  private
    FMemo: TMemo;
    procedure LogToMemo(const AText: string);
  protected
    procedure LogReceivedData(const AText, AData: string); override;
    procedure LogSentData(const AText, AData: string); override;
    procedure LogStatus(const AText: string); override;
  public
    constructor Create(AMemo: TMemo); reintroduce;
  end;

implementation

constructor TIdLogMemo.Create(AMemo: TMemo);
begin
  inherited Create(nil);
  FMemo := AMemo;
  Active := True;
end;

procedure TIdLogMemo.LogToMemo(const AText: string);
begin
  if Assigned(FMemo) then
  begin
    TThread.Queue(nil, procedure
    begin
      FMemo.Lines.Add(FormatDateTime('hh:nn:ss:zzz', Now).Trim + ' | ' + AText.Trim);
    end);
  end;
end;

procedure TIdLogMemo.LogReceivedData(const AText, AData: string);
begin
  LogToMemo('RECV: ' + AText.Trim);
end;

procedure TIdLogMemo.LogSentData(const AText, AData: string);
begin
  LogToMemo('SENT: ' + AText.Trim);
end;

procedure TIdLogMemo.LogStatus(const AText: string);
begin
  LogToMemo('STATUS: ' + AText.Trim);
end;

end.