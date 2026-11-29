unit uSshConnect;
{$mode objfpc}{$H+}
{ Loading a config, listing its hosts, building the ssh arguments and starting ssh in a terminal window
  (port of mk_ssh's connect_core.py). }

interface

uses
  Classes, SysUtils, uSshConfig;

type
  THost = record
    Name, Group: String;       { Group '' = none }
  end;
  THostArray = array of THost;

{ ConfigPath '' = ~/.ssh/config, else /etc/ssh/ssh_config; Resolved gets the real path (caller frees the result) }
function LoadConfig(const ConfigPath: String; out Resolved: String): TSshConfig;
function ListHosts(Cfg: TSshConfig): THostArray;
function BuildSshArgs(Cfg: TSshConfig; const Host, ConfigPath: String): TStringArray;
procedure LaunchSsh(const Host: String; Cfg: TSshConfig; const ConfigPath: String);
function ShellQuote(const S: String): String;

implementation

uses
  Process, StrUtils{$IFDEF UNIX}, BaseUnix{$ENDIF};

function LoadConfig(const ConfigPath: String; out Resolved: String): TSshConfig;
var
  P, UserCfg: String;
begin
  P := ConfigPath;
  if P = '' then
    begin
    UserCfg := ExpandHome('~') + PathDelim + '.ssh' + PathDelim + 'config';
    if FileExists(UserCfg) then P := UserCfg
    else if FileExists('/etc/ssh/ssh_config') then P := '/etc/ssh/ssh_config'
    else P := UserCfg;        { let the parser report "not found" }
    end;
  Resolved := RealPath(ExpandHome(P));
  try
    Result := ParseSshConfigFile(Resolved);
  except
    on E: ESshParse do
      raise Exception.Create('Could not parse ' + Resolved + ': ' + E.Message);
  end;
end;

{ Host nodes in source order, into Includes (also those inside Host blocks) }
procedure IterHostNodes(L: TNodeList; Cb: TList);
var
  i, k: Integer;
  N: TSshNode;
begin
  for i := 0 to L.Count - 1 do
    begin
    N := L[i];
    if N.NType = ntHost then
      begin
      Cb.Add(N);
      IterHostNodes(N.Body, Cb);
      end
    else if N.NType = ntInclude then
      for k := 0 to High(N.Files) do IterHostNodes(N.Files[k], Cb);
    end;
end;

function ListHosts(Cfg: TSshConfig): THostArray;
var
  Nodes: TList;
  i, k, j, Cnt: Integer;
  N: TSshNode;
  P: String;
  H: THost;
begin
  Result := nil;
  Cnt := 0;
  Nodes := TList.Create;
  try
    IterHostNodes(Cfg.Nodes, Nodes);
    for i := 0 to Nodes.Count - 1 do
      begin
      N := TSshNode(Nodes[i]);
      if LowerCase(N.Keyword) <> 'host' then Continue;
      for k := 0 to High(N.Patterns) do
        begin
        P := N.Patterns[k];
        { negations, wildcards and the catch-all are not aliases one can connect to }
        if (P = '*') or (Copy(P, 1, 1) = '!') or (Pos('*', P) > 0) or (Pos('?', P) > 0) then Continue;
        SetLength(Result, Cnt + 1);
        Result[Cnt].Name := P;
        Result[Cnt].Group := N.Group;
        Inc(Cnt);
        end;
      end;
  finally
    Nodes.Free;
  end;
  { stable insertion sort on the lower case name }
  for i := 1 to Cnt - 1 do
    begin
    H := Result[i];
    j := i - 1;
    while (j >= 0) and (CompareStr(LowerCase(Result[j].Name), LowerCase(H.Name)) > 0) do
      begin
      Result[j + 1] := Result[j];
      Dec(j);
      end;
    Result[j + 1] := H;
    end;
end;

procedure Add(var A: TStringArray; const S: String);
begin
  SetLength(A, Length(A) + 1);
  A[High(A)] := S;
end;

function BuildSshArgs(Cfg: TSshConfig; const Host, ConfigPath: String): TStringArray;
const
  Skip: array[0..8] of String = (
    'hostname', 'user', 'port', 'identityfile', 'proxyjump', 'forwardagent', 'compression',
    'stricthostkeychecking', 'userknownhostsfile');
var
  Eff: TSshOptions;
  S: String;
  L: TStringArray;
  i, k, j: Integer;
  Skipped: Boolean;
begin
  Result := nil;
  try
    Eff := Cfg.GetConfigForHost(Host);
  except
    on ESshUnsupported do
      begin
      { Match criteria that can not be evaluated here: hand the host to ssh itself, with the same config file }
      if ConfigPath <> '' then
        begin
        Add(Result, '-F'); Add(Result, ConfigPath); Add(Result, Host);
        end
      else Add(Result, Host);
      Exit;
      end;
  end;
  try
    { -F /dev/null: ssh must not read any other config, every option is passed explicitly }
    Add(Result, '-F'); Add(Result, '/dev/null');

    S := Eff.Scalar('hostname', Host);
    Add(Result, S);

    S := Eff.Scalar('user', '');
    if S <> '' then begin Add(Result, '-l'); Add(Result, S); end;

    S := Eff.Scalar('port', '');
    if S <> '' then begin Add(Result, '-p'); Add(Result, S); end;

    L := Eff.GetList('identityfile');
    if Eff.IndexOf('identityfile') >= 0 then
      for i := 0 to High(L) do begin Add(Result, '-i'); Add(Result, ExpandHome(L[i])); end;

    S := Eff.Scalar('proxyjump', '');
    if S <> '' then begin Add(Result, '-J'); Add(Result, S); end;

    if Eff.Scalar('forwardagent', '') = 'yes' then Add(Result, '-A');
    if Eff.Scalar('compression', '') = 'yes' then Add(Result, '-C');

    S := Eff.Scalar('stricthostkeychecking', '');
    if S <> '' then begin Add(Result, '-o'); Add(Result, 'StrictHostKeyChecking=' + S); end;

    L := Eff.GetList('userknownhostsfile');
    for i := 0 to High(L) do begin Add(Result, '-o'); Add(Result, 'UserKnownHostsFile=' + ExpandHome(L[i])); end;

    { the remaining options as -o key=value }
    for i := 0 to Eff.Count - 1 do
      begin
      Skipped := False;
      for k := 0 to High(Skip) do
        if Skip[k] = Eff.Items[i].Key then Skipped := True;
      if Skipped then Continue;
      for j := 0 to High(Eff.Items[i].Vals) do
        begin
        if Eff.Items[i].Vals[j] = '' then Continue;
        Add(Result, '-o'); Add(Result, Eff.Items[i].Key + '=' + Eff.Items[i].Vals[j]);
        end;
      end;
  finally
    Eff.Free;
  end;
end;

{ ------------------------------------------------------------------ launching }

function ShellQuote(const S: String): String;
var
  i: Integer;
  Safe: Boolean;
begin
  if S = '' then Exit('''''');
  Safe := True;
  for i := 1 to Length(S) do
    if not (S[i] in ['A'..'Z', 'a'..'z', '0'..'9', '@', '%', '+', '=', ':', ',', '.', '/', '-', '_']) then Safe := False;
  if Safe then Exit(S);
  Result := '''' + StringReplace(S, '''', '''"''"''', [rfReplaceAll]) + '''';
end;

function JoinQuoted(const A: array of String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(A) do
    begin
    if i > 0 then Result := Result + ' ';
    Result := Result + ShellQuote(A[i]);
    end;
end;

procedure Spawn(const Exe: String; const Params: array of String);
var
  P: TProcess;
  i: Integer;
begin
  P := TProcess.Create(nil);
  try
    P.Executable := Exe;
    for i := 0 to High(Params) do P.Parameters.Add(Params[i]);
    P.Options := [poNoConsole];
    P.Execute;       { not waited for: the terminal lives on by itself }
  finally
    P.Free;
  end;
end;

{$IFDEF LINUX}
type
  TTermDef = record
    Name: String;
    Args: array of String;     { the command prefix after the program name }
  end;

procedure LaunchLinux(const SshArgs: TStringArray);
const
  Names: array[0..8] of String = (
    'gnome-terminal', 'konsole', 'xfce4-terminal', 'mate-terminal', 'alacritty', 'kitty', 'tilix', 'lxterminal', 'xterm');
var
  Path, Exe, Cmd: String;
  i, k: Integer;
  Params: array of String;

  procedure P(const S: String);
  begin
    SetLength(Params, Length(Params) + 1);
    Params[High(Params)] := S;
  end;

begin
  Path := GetEnvironmentVariable('PATH');
  for i := 0 to High(Names) do
    begin
    Exe := ExeSearch(Names[i], Path);
    if Exe = '' then Continue;
    Params := nil;
    if Names[i] = 'gnome-terminal' then
      begin
      { no keep-open flag: wrap in bash -c 'ssh ...; exec bash' }
      Cmd := 'ssh -tt ' + JoinQuoted(SshArgs);
      P('--'); P('bash'); P('-c'); P(Cmd + '; exec bash');
      end
    else
      begin
      if Names[i] = 'konsole' then begin P('--noclose'); P('-e'); end
      else if Names[i] = 'xfce4-terminal' then begin P('--hold'); P('--command'); end
      else if Names[i] = 'mate-terminal' then begin P('--hold'); P('--command'); end
      else if Names[i] = 'alacritty' then P('-e')
      else if Names[i] = 'tilix' then P('-e')
      else if Names[i] = 'lxterminal' then P('-e')
      else if Names[i] = 'xterm' then begin P('-hold'); P('-e'); end;
      { kitty takes the command as it is }
      P('ssh'); P('-tt');
      for k := 0 to High(SshArgs) do P(SshArgs[k]);
      end;
    Spawn(Exe, Params);
    Exit;
    end;
  raise Exception.Create('No supported terminal found on this Linux system. Please install gnome-terminal, xterm, or alacritty.');
end;
{$ENDIF}

function AppleScriptEscape(const S: String): String;
begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
end;

procedure LaunchSsh(const Host: String; Cfg: TSshConfig; const ConfigPath: String);
var
  Args: TStringArray;
  i: Integer;
  Params: array of String;
begin
  Args := BuildSshArgs(Cfg, Host, ConfigPath);
  {$IFDEF LINUX}
  LaunchLinux(Args);
  {$ELSE}
    {$IFDEF DARWIN}
    { the command goes through a shell and an AppleScript string: two levels of quoting }
    Spawn('osascript', ['-e', 'tell application "Terminal" to do script "' +
      AppleScriptEscape('ssh -tt ' + JoinQuoted(Args)) + '"']);
    {$ELSE}
      {$IFDEF MSWINDOWS}
      SetLength(Params, Length(Args) + 1);
      Params[0] := 'ssh';
      for i := 0 to High(Args) do Params[i + 1] := Args[i];
      Spawn('wt.exe', Params);
      {$ELSE}
      raise Exception.Create('Unsupported platform');
      {$ENDIF}
    {$ENDIF}
  {$ENDIF}
end;

end.
