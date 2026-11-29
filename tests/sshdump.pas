program sshdump;
{$mode objfpc}{$H+}
{ sshdump --launch CONFIG HOST starts ssh in a terminal; else prints the hosts, their groups and the ssh arguments of a config: sshdump [config]; compare with tests/sshdump.py }
uses
  SysUtils, uSshConfig, uSshConnect;
var
  Cfg: TSshConfig;
  Res, S: String;
  H: THostArray;
  i, k: Integer;
  A: TStringArray;
begin
  if (ParamCount = 3) and (ParamStr(1) = '--launch') then
    begin
    Cfg := LoadConfig(ParamStr(2), Res);
    LaunchSsh(ParamStr(3), Cfg, Res);
    Exit;
    end;
  if ParamCount > 0 then Cfg := LoadConfig(ParamStr(1), Res) else Cfg := LoadConfig('', Res);
  H := ListHosts(Cfg);
  for i := 0 to High(H) do
    begin
    S := H[i].Name + ' | ' + H[i].Group + ' |';
    A := BuildSshArgs(Cfg, H[i].Name, Res);
    for k := 0 to High(A) do S := S + ' [' + A[k] + ']';
    WriteLn(S);
    end;
  Cfg.Free;
end.
