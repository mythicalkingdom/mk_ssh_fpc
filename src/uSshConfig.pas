unit uSshConfig;
{$mode objfpc}{$H+}
{ An OpenSSH client config parser and evaluator (port of mk_ssh's ssh_config.py).

  - tolerant of comments, blank lines, "Key value", "Key = value" and "Key=value", continuation lines
  - Host / Match blocks, Include (block aware, globbed, relative to ~/.ssh or /etc/ssh)
  - #GroupStart NAME / #GroupEnd comments give the hosts a group
  - GetConfigForHost: what ssh would use for a host (first value wins, IdentityFile etc. accumulate),
    Match host / user / exec are evaluated, other Match criteria raise ESshUnsupported
  Values are OpenSSH tokenized (quotes stripped, trailing # comments removed). }

interface

uses
  Classes, SysUtils, fgl;

type
  ESshParse = class(Exception);          { a malformed config (for instance an unterminated quote) }
  ESshUnsupported = class(Exception);    { a Match criterion this evaluator can not decide }

  TNodeType = (ntComment, ntBlank, ntDirective, ntHost, ntInclude);

  TSshNode = class;
  TNodeList = specialize TFPGObjectList<TSshNode>;

  TSshNode = class
  public
    NType: TNodeType;
    Text: String;                  { comment: the raw line }
    Key: String;                   { directive / include: the keyword as written }
    Values: TStringArray;          { directive / include: the tokenized value }
    Raw: String;                   { the value as written }
    Keyword: String;               { host: 'Host' or 'Match' as written }
    Patterns: TStringArray;        { host: the tokenized patterns / criteria }
    Body: TNodeList;               { host: the directives of the block }
    Files: array of TNodeList;     { include: the parsed nodes of every matched file }
    Group: String;                 { host: its group ('' = none) }
    SourceFile: String;
    SourceLine: Integer;
    constructor Create(AType: TNodeType);
    destructor Destroy; override;
  end;

  { one effective option: Key is lower case; a list option (IdentityFile ...) has IsList set }
  TSshOption = record
    Key: String;
    IsList: Boolean;
    Vals: TStringArray;
  end;

  TSshOptions = class
  public
    Items: array of TSshOption;
    function IndexOf(const AKey: String): Integer;
    function Has(const AKey: String): Boolean;
    function Scalar(const AKey, Def: String): String;     { the value, or the first one of a list }
    function GetList(const AKey: String): TStringArray;
    procedure SetScalar(const AKey, Val: String);
    procedure AddToList(const AKey, Val: String);
    function Count: Integer;
  end;

  TSshConfig = class
  public
    Nodes: TNodeList;
    constructor Create;
    destructor Destroy; override;
    class function Parse(const AText, ASourceFile: String): TSshConfig;
    procedure ResolveIncludes(const IncludeRoot: String; const Chain: TStringArray);
    procedure AssignGroups;
    function FindHostNode(const Hostname: String): TSshNode;
    function GetConfigForHost(const Hostname: String): TSshOptions;   { caller frees }
  end;

{ the whole entry point: read, parse, resolve the includes, assign the groups (caller frees) }
function ParseSshConfigFile(const APath: String): TSshConfig;
function RealPath(const P: String): String;
function ExpandHome(const P: String): String;

implementation

uses
  StrUtils, Process{$IFDEF UNIX}, BaseUnix{$ENDIF};

const
  MultiValueKeys: array[0..5] of String = (
    'identityfile', 'certificatefile', 'localforward', 'remoteforward', 'dynamicforward', 'sendenv');
  { keep the raw rest of the line (quotes and # are for the shell) }
  CommandValueKeys: array[0..3] of String = (
    'proxycommand', 'remotecommand', 'localcommand', 'knownhostscommand');

{ ------------------------------------------------------------------ small helpers }

function InArr(const S: String; const A: array of String): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(A) do
    if A[i] = S then Exit(True);
end;

procedure AddStr(var A: TStringArray; const S: String);
begin
  SetLength(A, Length(A) + 1);
  A[High(A)] := S;
end;

function IsSpace(C: Char): Boolean;
begin
  Result := C in [' ', #9, #10, #11, #12, #13];
end;

function JoinStr(const A: TStringArray; const Sep: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(A) do
    begin
    if i > 0 then Result := Result + Sep;
    Result := Result + A[i];
    end;
end;

{$IFDEF UNIX}
function c_realpath(Path, Resolved: PChar): PChar; cdecl; external 'c' name 'realpath';
{$ENDIF}

function RealPath(const P: String): String;
{$IFDEF UNIX}
var
  Buf: array[0..4096] of Char;
begin
  Result := ExpandFileName(P);
  if c_realpath(PChar(Result), @Buf[0]) <> nil then Result := StrPas(@Buf[0]);
end;
{$ELSE}
begin
  Result := ExpandFileName(P);
end;
{$ENDIF}

function HomeDir: String;
begin
  Result := GetEnvironmentVariable('HOME');
  if Result = '' then Result := GetEnvironmentVariable('USERPROFILE');
  Result := ExcludeTrailingPathDelimiter(Result);
end;

function ExpandHome(const P: String): String;
var
  H: String;
begin
  if P = '' then Exit(P);
  H := HomeDir;
  Result := StringReplace(P, '~', H, [rfReplaceAll]);
  Result := StringReplace(Result, '$HOME', H, [rfReplaceAll]);
  Result := StringReplace(Result, '%USERPROFILE%', H, [rfReplaceAll]);
end;

function IsAbsPath(const P: String): Boolean;
begin
  Result := (Copy(P, 1, 1) = PathDelim) or ((Length(P) > 2) and (P[2] = ':') and (P[3] in ['\', '/']));
end;

{ os.path.expanduser: a leading ~ or ~/ }
function ExpandUser(const P: String): String;
begin
  Result := P;
  if (P = '~') or (Copy(P, 1, 2) = '~/') then Result := HomeDir + Copy(P, 2, MaxInt);
end;

{ ------------------------------------------------------------------ nodes and options }

constructor TSshNode.Create(AType: TNodeType);
begin
  inherited Create;
  NType := AType;
  Body := nil;
end;

destructor TSshNode.Destroy;
var
  i: Integer;
begin
  Body.Free;
  for i := 0 to High(Files) do Files[i].Free;
  inherited Destroy;
end;

function TSshOptions.IndexOf(const AKey: String): Integer;
var
  i: Integer;
begin
  for i := 0 to High(Items) do
    if Items[i].Key = AKey then Exit(i);
  Result := -1;
end;

function TSshOptions.Has(const AKey: String): Boolean;
begin
  Result := IndexOf(AKey) >= 0;
end;

function TSshOptions.Count: Integer;
begin
  Result := Length(Items);
end;

function TSshOptions.Scalar(const AKey, Def: String): String;
var
  i: Integer;
begin
  i := IndexOf(AKey);
  if i < 0 then Exit(Def);
  if Length(Items[i].Vals) = 0 then Exit('');
  Result := Items[i].Vals[0];
end;

function TSshOptions.GetList(const AKey: String): TStringArray;
var
  i: Integer;
begin
  Result := nil;
  i := IndexOf(AKey);
  if i >= 0 then Result := Items[i].Vals;
end;

procedure TSshOptions.SetScalar(const AKey, Val: String);
var
  n: Integer;
begin
  n := Length(Items);
  SetLength(Items, n + 1);
  Items[n].Key := AKey;
  Items[n].IsList := False;
  SetLength(Items[n].Vals, 1);
  Items[n].Vals[0] := Val;
end;

procedure TSshOptions.AddToList(const AKey, Val: String);
var
  i: Integer;
begin
  i := IndexOf(AKey);
  if i < 0 then
    begin
    i := Length(Items);
    SetLength(Items, i + 1);
    Items[i].Key := AKey;
    Items[i].IsList := True;
    Items[i].Vals := nil;
    end;
  AddStr(Items[i].Vals, Val);
end;

{ ------------------------------------------------------------------ patterns }

{ ssh style wildcard match: only * and ? are special }
function GlobMatch(const Pat, Txt: String): Boolean;
var
  p, t, StarP, StarT: Integer;
begin
  p := 1; t := 1; StarP := 0; StarT := 0;
  while t <= Length(Txt) do
    begin
    if (p <= Length(Pat)) and (Pat[p] = '*') then
      begin
      StarP := p; StarT := t; Inc(p);
      end
    else if (p <= Length(Pat)) and ((Pat[p] = '?') or (Pat[p] = Txt[t])) then
      begin
      Inc(p); Inc(t);
      end
    else if StarP > 0 then
      begin
      p := StarP + 1; Inc(StarT); t := StarT;
      end
    else
      Exit(False);
    end;
  while (p <= Length(Pat)) and (Pat[p] = '*') do Inc(p);
  Result := p > Length(Pat);
end;

{ Host pattern list: any positive match and no negated match }
function MatchHost(const Patterns: TStringArray; const Hostname: String): Boolean;
var
  Name, P, Pat: String;
  Negated: Boolean;
  i: Integer;
begin
  Name := LowerCase(Hostname);
  Result := False;
  for i := 0 to High(Patterns) do
    begin
    P := Patterns[i];
    Negated := Copy(P, 1, 1) = '!';
    if Negated then Pat := LowerCase(Copy(P, 2, MaxInt)) else Pat := LowerCase(P);
    if GlobMatch(Pat, Name) then
      begin
      if Negated then Exit(False);
      Result := True;
      end;
    end;
end;

function CurrentUser: String;
begin
  Result := GetEnvironmentVariable('USER');
  if Result = '' then Result := GetEnvironmentVariable('LOGNAME');
  if Result = '' then Result := GetEnvironmentVariable('USERNAME');
end;

{ Match exec: run the command through the shell, true when it exits 0 within 5 seconds }
function RunMatchExec(const Cmd: String): Boolean;
var
  P: TProcess;
  T0: QWord;
begin
  Result := False;
  P := TProcess.Create(nil);
  try
    {$IFDEF MSWINDOWS}
    P.Executable := 'cmd.exe';
    P.Parameters.Add('/c');
    P.Parameters.Add(Cmd + ' >NUL 2>&1');
    P.Options := [poNoConsole];
    {$ELSE}
    P.Executable := '/bin/sh';
    P.Parameters.Add('-c');
    P.Parameters.Add('(' + Cmd + ') >/dev/null 2>&1');
    {$ENDIF}
    try
      P.Execute;
    except
      Exit(False);
    end;
    T0 := GetTickCount64;
    while P.Running do
      begin
      if GetTickCount64 - T0 > 5000 then
        begin
        P.Terminate(1);
        Exit(False);
        end;
      Sleep(5);
      end;
    Result := P.ExitStatus = 0;
  finally
    P.Free;
  end;
end;

function IsMatchKeyword(const S: String): Boolean;
begin
  Result := InArr(LowerCase(S), ['user', 'host', 'exec']);
end;

{ Match host PATTERN.. / user PATTERN.. / exec COMMAND, criteria combined (all must hold) }
function EvaluateMatchFor(const Patterns: TStringArray; const Hostname: String): Boolean;
var
  i: Integer;
  Kind, Cmd: String;
  Sub: TStringArray;
begin
  if Length(Patterns) = 0 then Exit(False);
  Result := True;
  i := 0;
  while i < Length(Patterns) do
    begin
    Kind := LowerCase(Patterns[i]);
    if (Kind = 'host') or (Kind = 'user') or (Kind = 'exec') then
      begin
      Sub := nil;
      Inc(i);
      while (i < Length(Patterns)) and not IsMatchKeyword(Patterns[i]) do
        begin
        AddStr(Sub, Patterns[i]);
        Inc(i);
        end;
      if Kind = 'host' then
        begin
        if not MatchHost(Sub, Hostname) then Exit(False);
        end
      else if Kind = 'user' then
        begin
        if not MatchHost(Sub, CurrentUser) then Exit(False);
        end
      else
        begin
        Cmd := JoinStr(Sub, ' ');
        if not RunMatchExec(Cmd) then Exit(False);   { a failed command is no match, the rest is not evaluated }
        end;
      end
    else
      raise ESshUnsupported.Create('Unsupported Match criterion ''' + Kind + ''' in Match block: ' + JoinStr(Patterns, ' '));
    end;
end;

{ ------------------------------------------------------------------ value tokenizer (OpenSSH argument semantics)
  whitespace separates; '..' and ".." quote (quotes stripped); a backslash outside quotes escapes whitespace,
  backslash and quotes; inside quotes it escapes the quotes and backslash; # starts a comment only at a token
  boundary; an unterminated quote is an error }

function Tokenize(const Text: String): TStringArray;
var
  Cur: String;
  InTok: Boolean;
  Quote: Char;
  i, n: Integer;
  C: Char;
begin
  Result := nil;
  Cur := '';
  InTok := False;
  Quote := #0;
  i := 1;
  n := Length(Text);
  while i <= n do
    begin
    C := Text[i];
    if Quote <> #0 then
      begin
      if (C = '\') and (i < n) and (Text[i + 1] in ['\', '"', '''']) then
        begin
        Cur := Cur + Text[i + 1];
        Inc(i, 2);
        Continue;
        end;
      if C = Quote then Quote := #0 else Cur := Cur + C;
      end
    else if C in ['"', ''''] then
      begin
      Quote := C;
      InTok := True;
      end
    else if (C = '\') and (i < n) and (Text[i + 1] in [' ', #9, '\', '"', '''']) then
      begin
      Cur := Cur + Text[i + 1];
      InTok := True;
      Inc(i, 2);
      Continue;
      end
    else if C in [' ', #9] then
      begin
      if InTok then
        begin
        AddStr(Result, Cur);
        Cur := '';
        InTok := False;
        end;
      end
    else if C = '#' then
      begin
      if InTok then Cur := Cur + C else Break;
      end
    else
      begin
      Cur := Cur + C;
      InTok := True;
      end;
    Inc(i);
    end;
  if Quote <> #0 then raise ESshParse.Create('unterminated quote in value: ''' + Text + '''');
  if InTok then AddStr(Result, Cur);
end;

function DirectiveValues(const Key, RawValue: String): TStringArray;
begin
  Result := nil;
  if InArr(LowerCase(Key), CommandValueKeys) then AddStr(Result, RawValue)
  else Result := Tokenize(RawValue);
end;

{ ------------------------------------------------------------------ parser }

constructor TSshConfig.Create;
begin
  inherited Create;
  Nodes := TNodeList.Create(True);
end;

destructor TSshConfig.Destroy;
begin
  Nodes.Free;
  inherited Destroy;
end;

type
  TLine = record
    IsComment: Boolean;
    Text, Leading: String;
    Num: Integer;
  end;

  TParser = class
  public
    Lines: TStringList;
    Idx: Integer;
    SourceFile: String;
    function ReadLogical(out L: TLine): Boolean;
    function ParseKV(const Text: String; out Key, Value: String): Boolean;
    function ParseBody: TNodeList;
  end;

function TParser.ReadLogical(out L: TLine): Boolean;
var
  Raw, Buf: String;
begin
  Result := False;
  if Idx >= Lines.Count then Exit;
  L.Num := Idx + 1;
  Raw := Lines[Idx];
  Inc(Idx);
  L.Leading := Copy(Raw, 1, Length(Raw) - Length(TrimLeft(Raw)));
  L.IsComment := Copy(Trim(Raw), 1, 1) = '#';
  if L.IsComment then
    begin
    L.Text := Raw;
    Exit(True);
    end;
  Buf := Raw;
  while (Copy(TrimRight(Buf), Length(TrimRight(Buf)), 1) = '\') and (Idx < Lines.Count) do
    begin
    Buf := TrimRight(Buf);
    Buf := Copy(Buf, 1, Length(Buf) - 1) + ' ' + Trim(Lines[Idx]);
    Inc(Idx);
    end;
  if Copy(TrimRight(Buf), Length(TrimRight(Buf)), 1) = '\' then
    begin
    Buf := TrimRight(Buf);
    Buf := Copy(Buf, 1, Length(Buf) - 1);
    end;
  L.Text := Buf;
  Result := True;
end;

{ "Key value", "Key = value" and "Key=value" }
function TParser.ParseKV(const Text: String; out Key, Value: String): Boolean;
var
  T: String;
  p, q: Integer;
begin
  T := Trim(Text);
  p := 1;
  while (p <= Length(T)) and not IsSpace(T[p]) and (T[p] <> '=') do Inc(p);
  if p = 1 then Exit(False);
  Key := Copy(T, 1, p - 1);
  q := p;
  while (q <= Length(T)) and IsSpace(T[q]) do Inc(q);
  if (q <= Length(T)) and (T[q] = '=') then Inc(q);
  while (q <= Length(T)) and IsSpace(T[q]) do Inc(q);
  Value := Trim(Copy(T, q, MaxInt));
  Result := True;
end;

{ a Host / Match body: a following Host or Match line ends it }
function TParser.ParseBody: TNodeList;
var
  L: TLine;
  Start: Integer;
  K, V: String;
  N: TSshNode;
begin
  Result := TNodeList.Create(True);
  while True do
    begin
    Start := Idx;
    if not ReadLogical(L) then Break;
    if L.IsComment then
      begin
      N := TSshNode.Create(ntComment);
      N.Text := L.Text; N.SourceFile := SourceFile; N.SourceLine := L.Num;
      Result.Add(N);
      Continue;
      end;
    if Trim(L.Text) = '' then
      begin
      N := TSshNode.Create(ntBlank);
      N.SourceFile := SourceFile; N.SourceLine := L.Num;
      Result.Add(N);
      Continue;
      end;
    if not ParseKV(L.Text, K, V) then Continue;
    if (LowerCase(K) = 'host') or (LowerCase(K) = 'match') then
      begin
      Idx := Start;
      Break;
      end;
    N := TSshNode.Create(ntDirective);
    N.Key := K;
    N.Values := DirectiveValues(K, V);
    N.Raw := V;
    N.SourceFile := SourceFile; N.SourceLine := L.Num;
    Result.Add(N);
    end;
end;

class function TSshConfig.Parse(const AText, ASourceFile: String): TSshConfig;
var
  P: TParser;
  L: TLine;
  K, V: String;
  N: TSshNode;
begin
  Result := TSshConfig.Create;
  P := TParser.Create;
  try
    P.Lines := TStringList.Create;
    try
      P.Lines.Text := AText;
      P.Idx := 0;
      P.SourceFile := ASourceFile;
      while P.ReadLogical(L) do
        begin
        if L.IsComment then
          begin
          N := TSshNode.Create(ntComment);
          N.Text := L.Text;
          Result.Nodes.Add(N);
          Continue;
          end;
        if Trim(L.Text) = '' then
          begin
          Result.Nodes.Add(TSshNode.Create(ntBlank));
          Continue;
          end;
        if not P.ParseKV(L.Text, K, V) then Continue;
        if (LowerCase(K) = 'host') or (LowerCase(K) = 'match') then
          begin
          N := TSshNode.Create(ntHost);
          N.Keyword := K;
          N.Patterns := Tokenize(V);
          N.Raw := V;
          N.SourceFile := ASourceFile; N.SourceLine := L.Num;
          N.Body := P.ParseBody;
          Result.Nodes.Add(N);
          end
        else
          begin
          N := TSshNode.Create(ntDirective);
          N.Key := K;
          N.Values := DirectiveValues(K, V);
          N.Raw := V;
          Result.Nodes.Add(N);
          end;
        end;
    finally
      P.Lines.Free;
    end;
  finally
    P.Free;
  end;
end;

{ ------------------------------------------------------------------ includes
  every Include becomes an include node that keeps its place and holds the parsed content of the matched files
  (one list per file, in order): nothing is flattened, the evaluation decides what applies }

{ the files a path pattern matches, sorted (the wildcards * ? [..] may be in any part of the path) }
procedure GlobInto(const Base: String; const Parts: TStringArray; Idx: Integer; Res: TStringList);
var
  Part, Next: String;
  SR: TSearchRec;
  List: TStringList;
  i: Integer;
begin
  if Idx > High(Parts) then
    begin
    if (Base <> '') and (FileExists(Base) or DirectoryExists(Base)) then Res.Add(Base);
    Exit;
  end;
  Part := Parts[Idx];
  if (Pos('*', Part) = 0) and (Pos('?', Part) = 0) then
    begin
    if Base = '' then Next := Part
    else if Base = PathDelim then Next := PathDelim + Part
    else Next := Base + PathDelim + Part;
    if (Idx = High(Parts)) or DirectoryExists(Next) then GlobInto(Next, Parts, Idx + 1, Res);
    Exit;
    end;
  List := TStringList.Create;
  try
    if FindFirst(IncludeTrailingPathDelimiter(IfThen(Base = '', '.', Base)) + '*', faAnyFile, SR) = 0 then
      begin
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Name[1] = '.') and (Part[1] <> '.') then Continue;     { hidden files need an explicit dot }
        if GlobMatch(Part, SR.Name) then List.Add(SR.Name);
      until FindNext(SR) <> 0;
      FindClose(SR);
      end;
    List.CaseSensitive := True;
    List.Sorted := True;
    for i := 0 to List.Count - 1 do
      begin
      if Base = '' then Next := List[i]
      else if Base = PathDelim then Next := PathDelim + List[i]
      else Next := Base + PathDelim + List[i];
      if (Idx = High(Parts)) or DirectoryExists(Next) then GlobInto(Next, Parts, Idx + 1, Res);
      end;
  finally
    List.Free;
  end;
end;

function Glob(const Pattern: String): TStringList;
var
  Parts: TStringArray;
  Base: String;
begin
  Result := TStringList.Create;
  Result.CaseSensitive := True;
  if Pattern = '' then Exit;
  Parts := Pattern.Split([PathDelim], TStringSplitOptions.ExcludeEmpty);
  if Pattern[1] = PathDelim then Base := PathDelim else Base := '';
  GlobInto(Base, Parts, 0, Result);
  Result.Sort;
end;

function InChain(const Chain: TStringArray; const S: String): Boolean;
begin
  Result := InArr(S, Chain);
end;

function LoadTextFile(const Path: String): String;
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, FS.Size);
    if FS.Size > 0 then FS.ReadBuffer(Result[1], FS.Size);
  finally
    FS.Free;
  end;
end;

function ResolveNodes(Nodes: TNodeList; const Root: String; const Chain: TStringArray): TNodeList; forward;

function ExpandInclude(Node: TSshNode; const Root: String; const Chain: TStringArray): TSshNode;
var
  Inc_: TSshNode;
  Pattern, Full, Real_: String;
  Matches: TStringList;
  Sub: TSshConfig;
  FileNodes: TNodeList;
  NewChain: TStringArray;
  i, k: Integer;
begin
  Inc_ := TSshNode.Create(ntInclude);
  Inc_.Key := Node.Key;
  Inc_.Values := Node.Values;
  Inc_.Raw := Node.Raw;
  for k := 0 to High(Node.Values) do
    begin
    Pattern := Node.Values[k];
    Full := ExpandUser(Pattern);
    if not IsAbsPath(Full) then Full := IncludeTrailingPathDelimiter(Root) + Full;
    if DirectoryExists(Full) then Matches := Glob(IncludeTrailingPathDelimiter(Full) + '*')
    else Matches := Glob(Full);
    try
      for i := 0 to Matches.Count - 1 do
        begin
        Real_ := RealPath(Matches[i]);
        if InChain(Chain, Real_) or not FileExists(Real_) or DirectoryExists(Real_) then Continue;
        Sub := TSshConfig.Parse(LoadTextFile(Real_), Real_);
        try
          NewChain := Copy(Chain);
          AddStr(NewChain, Real_);
          FileNodes := ResolveNodes(Sub.Nodes, Root, NewChain);
          SetLength(Inc_.Files, Length(Inc_.Files) + 1);
          Inc_.Files[High(Inc_.Files)] := FileNodes;
        finally
          Sub.Free;
        end;
        end;
    finally
      Matches.Free;
    end;
    end;
  Result := Inc_;
end;

{ moves the nodes of a list over into a new list, Include directives replaced by include nodes }
function ResolveNodes(Nodes: TNodeList; const Root: String; const Chain: TStringArray): TNodeList;
var
  i: Integer;
  N: TSshNode;
  Body: TNodeList;
begin
  Result := TNodeList.Create(True);
  Nodes.FreeObjects := False;
  try
    for i := 0 to Nodes.Count - 1 do
      begin
      N := Nodes[i];
      if (N.NType = ntDirective) and (LowerCase(N.Key) = 'include') then
        begin
        Result.Add(ExpandInclude(N, Root, Chain));
        N.Free;
        end
      else if N.NType = ntHost then
        begin
        Body := ResolveNodes(N.Body, Root, Chain);
        N.Body.Free;
        N.Body := Body;
        Result.Add(N);
        end
      else
        Result.Add(N);
      end;
    Nodes.Clear;
  finally
    Nodes.FreeObjects := True;
  end;
end;

procedure TSshConfig.ResolveIncludes(const IncludeRoot: String; const Chain: TStringArray);
var
  Root: String;
  New: TNodeList;
begin
  Root := IncludeRoot;
  if Root = '' then
    begin
    { relative includes resolve against ~/.ssh for a user config, /etc/ssh for the system one }
    if (Nodes.Count > 0) and (Copy(Nodes[0].SourceFile, 1, 8) = '/etc/ssh') then Root := '/etc/ssh'
    else Root := HomeDir + PathDelim + '.ssh';
    end;
  New := ResolveNodes(Nodes, Root, Chain);
  Nodes.Free;
  Nodes := New;
end;

{ ------------------------------------------------------------------ groups (#GroupStart NAME / #GroupEnd) }

procedure TSshConfig.AssignGroups;
var
  Current: String;

  procedure Scan(const Text: String);
  var
    T: String;
    Rest: String;
    p: Integer;
  begin
    T := Trim(Text);
    p := 1;
    while (p <= Length(T)) and not IsSpace(T[p]) do Inc(p);
    if Copy(T, 1, p - 1) = '#GroupStart' then
      begin
      Rest := Trim(Copy(T, p, MaxInt));
      { split on whitespace and join with single spaces }
      Rest := StringReplace(Rest, #9, ' ', [rfReplaceAll]);
      while Pos('  ', Rest) > 0 do Rest := StringReplace(Rest, '  ', ' ', [rfReplaceAll]);
      if Rest = '' then Rest := 'ungrouped';
      Current := Rest;
      end
    else if Copy(T, 1, p - 1) = '#GroupEnd' then Current := '';
  end;

  procedure Walk(L: TNodeList);
  var
    i, k: Integer;
    N: TSshNode;
  begin
    for i := 0 to L.Count - 1 do
      begin
      N := L[i];
      case N.NType of
        ntComment: Scan(N.Text);
        ntInclude: for k := 0 to High(N.Files) do Walk(N.Files[k]);
        ntHost:
          begin
          N.Group := Current;
          Walk(N.Body);
          end;
      end;
      end;
  end;

begin
  Current := '';
  Walk(Nodes);
end;

{ ------------------------------------------------------------------ lookup }

function TSshConfig.FindHostNode(const Hostname: String): TSshNode;

  function Walk(L: TNodeList): TSshNode;
  var
    i, k: Integer;
    N: TSshNode;
  begin
    Result := nil;
    for i := 0 to L.Count - 1 do
      begin
      N := L[i];
      if N.NType = ntHost then
        begin
        if (LowerCase(N.Keyword) = 'host') and MatchHost(N.Patterns, Hostname) then Exit(N);
        Result := Walk(N.Body);
        if Result <> nil then Exit;
        end
      else if N.NType = ntInclude then
        for k := 0 to High(N.Files) do
          begin
          Result := Walk(N.Files[k]);
          if Result <> nil then Exit;
          end;
      end;
  end;

begin
  Result := Walk(Nodes);
end;

{ what ssh would use for the host (OpenSSH semantics): the first value of a key wins, IdentityFile and friends
  accumulate, a Host / Match section resets the condition for its body, an Include inherits the enclosing one }
function TSshConfig.GetConfigForHost(const Hostname: String): TSshOptions;
var
  R: TSshOptions;

  procedure Apply(N: TSshNode);
  var
    Key, Tok, Pat: String;
    i, k, j: Integer;
    Keep: TStringArray;
  begin
    Key := LowerCase(N.Key);
    if Key = 'include' then Exit;
    if Key = 'sendenv' then
      begin
      { token level, '-NAME' removes by glob (case sensitive) }
      i := R.IndexOf(Key);
      if i < 0 then
        begin
        i := Length(R.Items);
        SetLength(R.Items, i + 1);
        R.Items[i].Key := Key;
        R.Items[i].IsList := True;
        R.Items[i].Vals := nil;
        end;
      for k := 0 to High(N.Values) do
        begin
        Tok := N.Values[k];
        if (Copy(Tok, 1, 1) = '-') and (Length(Tok) > 1) then
          begin
          Pat := Copy(Tok, 2, MaxInt);
          Keep := nil;
          for j := 0 to High(R.Items[i].Vals) do
            if not GlobMatch(Pat, R.Items[i].Vals[j]) then AddStr(Keep, R.Items[i].Vals[j]);
          R.Items[i].Vals := Keep;
          end
        else AddStr(R.Items[i].Vals, Tok);
        end;
      end
    else if InArr(Key, MultiValueKeys) then
      R.AddToList(Key, JoinStr(N.Values, ' '))      { one entry per directive line }
    else if not R.Has(Key) then
      R.SetScalar(Key, JoinStr(N.Values, ' '));     { first value wins }
  end;

  procedure Walk(L: TNodeList; Active: Boolean);
  var
    i, k: Integer;
    N: TSshNode;
    Cond: Boolean;
    Kw: String;
  begin
    for i := 0 to L.Count - 1 do
      begin
      N := L[i];
      case N.NType of
        ntDirective: if Active then Apply(N);
        ntHost:
          begin
          if not Active then Continue;          { a parent that did not match: its nested conditions are not evaluated }
          Kw := LowerCase(N.Keyword);
          if Kw = 'host' then Cond := MatchHost(N.Patterns, Hostname)
          else if Kw = 'match' then Cond := EvaluateMatchFor(N.Patterns, Hostname)
          else raise ESshUnsupported.Create('Unknown section type: ' + N.Keyword);
          Walk(N.Body, Cond);
          end;
        ntInclude:
          if Active then
            for k := 0 to High(N.Files) do Walk(N.Files[k], True);   { each file is entered with the caller's state }
      end;
      end;
  end;

begin
  R := TSshOptions.Create;
  try
    Walk(Nodes, True);
  except
    R.Free;
    raise;
  end;
  Result := R;
end;

function ParseSshConfigFile(const APath: String): TSshConfig;
var
  Real_: String;
  Chain: TStringArray;
begin
  Real_ := RealPath(ExpandUser(APath));
  if not FileExists(Real_) then
    raise EFOpenError.Create('[Errno 2] No such file or directory: ''' + Real_ + '''');
  Result := TSshConfig.Parse(LoadTextFile(Real_), Real_);
  try
    Chain := nil;
    AddStr(Chain, Real_);
    Result.ResolveIncludes('', Chain);
    Result.AssignGroups;
  except
    Result.Free;
    raise;
  end;
end;

end.
