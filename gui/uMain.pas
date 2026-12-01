unit uMain;
{$mode objfpc}{$H+}
{ mk_ssh - the main window: a grouped host list on the left, what ssh would use for the chosen host on the right,
  Connect starts ssh in a terminal.  The same look as the Python / Tk version. }

interface

uses
  Classes, SysUtils, Graphics, Forms, Controls, StdCtrls, ExtCtrls, Dialogs, Menus, Clipbrd, LCLType, LCLIntf, Math,
  LazUTF8, Types, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen,
  uWidgets, uSshConfig, uSshConnect, uAbout, mkssh_version;

type
  { ---------------------------------------------------------------- the host list }
  TRowKind = (rkEmpty, rkHeader, rkHost);
  TRow = record
    Kind: TRowKind;
    Text, Group: String;
    Y, H: Integer;
  end;
  TNameEvent = procedure(const AName: String) of object;

  THostList = class(TThinScrollView)
  private
    FRows: array of TRow;
    FSelected: String;
    FHover: Integer;
    FOnSelect, FOnConnect, FOnToggle: TNameEvent;
    function RowAt(X, Y: Integer): Integer;
    procedure SetSelected(const Value: String);
  protected
    procedure PaintContent(B: TBGRABitmap); override;
    procedure ContentMouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure ContentMouseMove(Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Rebuild(const Hosts: THostArray; const Filter, OpenGroup: String);
    property Selected: String read FSelected write SetSelected;
    property OnSelect: TNameEvent read FOnSelect write FOnSelect;
    property OnConnect: TNameEvent read FOnConnect write FOnConnect;
    property OnToggle: TNameEvent read FOnToggle write FOnToggle;
  end;

  { ---------------------------------------------------------------- the details text }
  TDStyle = (dsPlain, dsKey, dsVal, dsHeader, dsMeta);
  TDSeg = record
    Txt: String;
    St: TDStyle;
  end;
  TDLine = record
    Segs: array of TDSeg;
    Y, H: Integer;
    Plain: String;
    Xs: array of Integer;      { x of every character boundary, measured when needed }
  end;
  TDPos = record
    Line, Col: Integer;
  end;

  TDetailView = class(TThinScrollView)
  private
    FLines: array of TDLine;
    FSelA, FSelB: TDPos;       { the anchor and the other end }
    FHasSel, FDragging: Boolean;
    function LineXs(L: Integer): TIntegerDynArray;
    function PosAt(X, Y: Integer): TDPos;
    procedure Order(out A, B: TDPos);
    procedure StyleOf(St: TDStyle; out AName: String; out Pt: Double; out Bold, Ital: Boolean; out C: Integer);
  protected
    procedure PaintContent(B: TBGRABitmap); override;
    procedure ContentMouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure ContentMouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure ContentMouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Clear;
    procedure Add(const Txt: String; St: TDStyle);        { onto the last line }
    procedure NewLine;
    procedure Finish;                                     { measure, size the scroll area }
    procedure SetMessage(const Msg: String);
    function SelectedText: String;
    function HasSelection: Boolean;
  end;

  { ---------------------------------------------------------------- the window }
  TMainForm = class(TForm)
  private
    BtnReload, BtnConfig, BtnEdit, BtnConnect, BtnMenu: TFlatButton;
    MainMenu_: TPopupMenu;
    FilterFrame, FilterInner, DetailFrame: TPanel;
    FilterEd: TEdit;
    StatusLbl: TLabel;
    Hosts: THostList;
    Details: TDetailView;
    StatusTimer, WatchTimer: TTimer;
    Cfg: TSshConfig;
    ConfigPath, SelectedHost, OpenGroup: String;
    LastMTime: TDateTime;
    LastMTimePath: String;
    HostArr: THostArray;
    procedure DoLayout;
    procedure FormResizeEv(Sender: TObject);
    procedure FormWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure FormKeyDownEv(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormCloseEv(Sender: TObject; var CloseAction: TCloseAction);
    procedure ReloadClick(Sender: TObject);
    procedure ConfigClick(Sender: TObject);
    procedure EditClick(Sender: TObject);
    procedure ConnectClick(Sender: TObject);
    procedure MenuClick(Sender: TObject);
    procedure AboutClick(Sender: TObject);
    procedure QuitClick(Sender: TObject);
    procedure FilterChange(Sender: TObject);
    procedure StatusTick(Sender: TObject);
    procedure WatchTick(Sender: TObject);
    procedure HostSelected(const AName: String);
    procedure HostConnect(const AName: String);
    procedure GroupToggled(const AName: String);
    procedure RenderHosts;
    procedure ShowMessage_(const Msg: String);
    procedure PreviewHost(const Host: String);
    procedure SetStatus(const Msg: String; Duration: Integer = 3000);
    procedure ReloadStatusText;
    procedure LoadInto(const Path: String; Reload: Boolean);
    procedure ErrorBox(const Title, Msg: String);
    procedure SetConfig(NewCfg: TSshConfig; const Resolved: String);
    procedure TryOptions;
  public
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MainForm: TMainForm;

implementation

var
  Meter: TBGRABitmap;        { for measuring text }

{ ================================================================== THostList }

constructor THostList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHover := -1;
end;

procedure THostList.SetSelected(const Value: String);
begin
  FSelected := Value;
  DiscardBitmap;
end;

{ the rows the Tk version packed: a group name (clickable), and under the open group its hosts }
procedure THostList.Rebuild(const Hosts: THostArray; const Filter, OpenGroup: String);
var
  Groups: TStringList;
  i, g, n, Y, HH, RH: Integer;
  GName, F: String;
  Any: Boolean;

  procedure AddRow(K: TRowKind; const T, G: String; AY, AH: Integer);
  begin
    SetLength(FRows, n + 1);
    FRows[n].Kind := K; FRows[n].Text := T; FRows[n].Group := G; FRows[n].Y := AY; FRows[n].H := AH;
    Inc(n);
  end;

begin
  FRows := nil;
  FHover := -1;
  n := 0;
  Y := 0;
  HH := LineH(Meter, SegoeName, 14, False, False) + 2;
  RH := LineH(Meter, SegoeName, 12, False, False) + 2;
  F := LowerCase(Filter);

  { the groups in the order they first appear (the hosts are sorted by name) }
  Groups := TStringList.Create;
  try
    Groups.CaseSensitive := True;
    for i := 0 to High(Hosts) do
      begin
      GName := Hosts[i].Group;
      if GName = '' then GName := 'ungrouped';
      if Groups.IndexOf(GName) < 0 then Groups.Add(GName);
      end;
    if Groups.Count = 0 then
      AddRow(rkEmpty, 'No hosts found', '', S_(20), LineH(Meter, SegoeName, 11, False, False) + 2)
    else
      for g := 0 to Groups.Count - 1 do
        begin
        Any := False;
        for i := 0 to High(Hosts) do
          begin
          GName := Hosts[i].Group;
          if GName = '' then GName := 'ungrouped';
          if (GName = Groups[g]) and ((F = '') or (Pos(F, LowerCase(Hosts[i].Name)) > 0)) then Any := True;
          end;
        if not Any then Continue;        { a group without a matching host is hidden }
        Inc(Y, S_(8));
        AddRow(rkHeader, Groups[g], Groups[g], Y, HH);
        Inc(Y, HH + S_(2));
        { one group open at a time; while filtering every group shows its matches }
        if (OpenGroup = Groups[g]) or (F <> '') then
          for i := 0 to High(Hosts) do
            begin
            GName := Hosts[i].Group;
            if GName = '' then GName := 'ungrouped';
            if (GName = Groups[g]) and ((F = '') or (Pos(F, LowerCase(Hosts[i].Name)) > 0)) then
              begin
              AddRow(rkHost, Hosts[i].Name, Groups[g], Y, RH);
              Inc(Y, RH);
              end;
            end;
        end;
  finally
    Groups.Free;
  end;
  if (Length(FRows) > 0) and (FRows[High(FRows)].Kind = rkEmpty) then Y := FRows[0].Y + FRows[0].H + S_(20);
  SetContentSize(0, Y);
end;

function THostList.RowAt(X, Y: Integer): Integer;
var
  i, T: Integer;
begin
  Result := -1;
  if (X < 0) or (Y < 0) then Exit;
  Y := Y + FOffY;
  for i := 0 to High(FRows) do
    if (Y >= FRows[i].Y) and (Y < FRows[i].Y + FRows[i].H) then
      begin
      T := S_(20);
      if (FRows[i].Kind = rkHost) and ((X < T) or (X >= Width - T)) then Exit(-1);
      Exit(i);
      end;
end;

procedure THostList.PaintContent(B: TBGRABitmap);
var
  i, Y, T, Sz: Integer;
  R: TRow;
  Sel: Boolean;
  Bg, Fg: Integer;
begin
  T := S_(20);
  for i := 0 to High(FRows) do
    begin
    R := FRows[i];
    Y := R.Y - FOffY;
    if (Y + R.H < 0) or (Y > Height) then Continue;
    case R.Kind of
      rkEmpty:
        begin
        SetFont(B, SegoeName, 11, False, False);
        Sz := B.TextSize(R.Text).cx;
        B.TextOut((Width - Sz) div 2, Y + 1, R.Text, RGBPix(CMuted));
        end;
      rkHeader:
        begin
        SetFont(B, SegoeName, 14, False, False);
        B.TextOut(S_(6), Y + 1, R.Text, RGBPix(CNavy));
        end;
      rkHost:
        begin
        Sel := R.Text = FSelected;
        Bg := ClWhite_; Fg := 0;
        if Sel then begin Bg := CSelect; Fg := ClWhite_; end
        else if i = FHover then Bg := CHover;
        B.FillRect(T, Y, Width - T, Y + R.H, RGBPix(Bg), dmSet);
        SetFont(B, SegoeName, 12, False, False);
        B.TextOut(T + S_(8), Y + 1, R.Text, RGBPix(Fg));
        end;
    end;
    end;
end;

procedure THostList.ContentMouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  if Button <> mbLeft then Exit;
  i := RowAt(X, Y);
  if i < 0 then Exit;
  case FRows[i].Kind of
    rkHeader: if Assigned(FOnToggle) then FOnToggle(FRows[i].Group);
    rkHost:
      if ssDouble in Shift then
        begin
        if Assigned(FOnSelect) then FOnSelect(FRows[i].Text);
        if Assigned(FOnConnect) then FOnConnect(FRows[i].Text);
        end
      else if Assigned(FOnSelect) then FOnSelect(FRows[i].Text);
  end;
end;

procedure THostList.ContentMouseMove(Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  i := RowAt(X, Y);
  if (i >= 0) and (FRows[i].Kind = rkHeader) then Cursor := crHandPoint else Cursor := crDefault;
  if (i >= 0) and (FRows[i].Kind <> rkHost) then i := -1;
  if i <> FHover then
    begin
    FHover := i;
    DiscardBitmap;
    end;
end;

{ ================================================================== TDetailView }

constructor TDetailView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Cursor := crIBeam;
end;

procedure TDetailView.StyleOf(St: TDStyle; out AName: String; out Pt: Double; out Bold, Ital: Boolean; out C: Integer);
begin
  AName := MonoName; Pt := 11; Bold := False; Ital := False; C := 0;
  case St of
    dsKey: begin Bold := True; C := CNavy; end;
    dsVal: C := CText;
    dsHeader: begin AName := SegoeName; Pt := 12; Bold := True; C := CRed; end;
    dsMeta: begin Pt := 10; Ital := True; C := CMuted; end;
  end;
end;

procedure TDetailView.Clear;
begin
  FLines := nil;
  SetLength(FLines, 1);
  FHasSel := False;
  FDragging := False;
end;

procedure TDetailView.Add(const Txt: String; St: TDStyle);
var
  L, n: Integer;
begin
  if Txt = '' then Exit;
  if Length(FLines) = 0 then SetLength(FLines, 1);
  L := High(FLines);
  n := Length(FLines[L].Segs);
  SetLength(FLines[L].Segs, n + 1);
  FLines[L].Segs[n].Txt := Txt;
  FLines[L].Segs[n].St := St;
  FLines[L].Plain := FLines[L].Plain + Txt;
end;

procedure TDetailView.NewLine;
begin
  if Length(FLines) = 0 then SetLength(FLines, 1);
  SetLength(FLines, Length(FLines) + 1);
end;

procedure TDetailView.SetMessage(const Msg: String);
var
  p: Integer;
  S: String;
begin
  Clear;
  S := Msg;
  repeat
    p := Pos(#10, S);
    if p = 0 then begin Add(S, dsPlain); Break; end;
    Add(Copy(S, 1, p - 1), dsPlain);
    NewLine;
    S := Copy(S, p + 1, MaxInt);
  until False;
  Finish;
end;

{ the line heights (the tallest font on a line) and the size of the whole text }
procedure TDetailView.Finish;
var
  i, k, Y, H, W, MaxW, Pad: Integer;
  AName: String;
  Pt: Double;
  Bold, Ital: Boolean;
  C: Integer;
begin
  Pad := S_(6);
  Y := Pad;
  MaxW := 0;
  for i := 0 to High(FLines) do
    begin
    StyleOf(dsPlain, AName, Pt, Bold, Ital, C);
    H := LineH(Meter, AName, Pt, Bold, Ital);                  { an empty line has the height of the plain font }
    W := 0;
    if Length(FLines[i].Segs) > 0 then
      begin
      H := 0;
      for k := 0 to High(FLines[i].Segs) do
        begin
        StyleOf(FLines[i].Segs[k].St, AName, Pt, Bold, Ital, C);
        H := Max(H, LineH(Meter, AName, Pt, Bold, Ital));
        SetFont(Meter, AName, Pt, Bold, Ital);
        Inc(W, Meter.TextSize(FLines[i].Segs[k].Txt).cx);
        end;
      end;
    FLines[i].Y := Y;
    FLines[i].H := H;
    FLines[i].Xs := nil;
    Inc(Y, H);
    MaxW := Max(MaxW, W);
    end;
  FOffX := 0; FOffY := 0;
  FWheelY := 4 * LineH(Meter, MonoName, 11, False, False);     { four lines per wheel notch like Tk }
  SetContentSize(MaxW + 2 * Pad, Y + Pad);
end;

{ x of every character boundary of a line (measured with the fonts of its segments) }
function TDetailView.LineXs(L: Integer): TIntegerDynArray;
var
  k, c, n, Base, Cnt: Integer;
  AName, S: String;
  Pt: Double;
  Bold, Ital: Boolean;
  Col: Integer;
begin
  if (Length(FLines[L].Xs) = 0) then
    begin
    Cnt := UTF8Length(FLines[L].Plain);
    SetLength(FLines[L].Xs, Cnt + 1);
    FLines[L].Xs[0] := S_(6);
    Base := S_(6);
    n := 0;
    for k := 0 to High(FLines[L].Segs) do
      begin
      StyleOf(FLines[L].Segs[k].St, AName, Pt, Bold, Ital, Col);
      SetFont(Meter, AName, Pt, Bold, Ital);
      S := FLines[L].Segs[k].Txt;
      for c := 1 to UTF8Length(S) do
        FLines[L].Xs[n + c] := Base + Meter.TextSize(UTF8Copy(S, 1, c)).cx;
      Inc(n, UTF8Length(S));
      Base := FLines[L].Xs[n];
      end;
    end;
  Result := FLines[L].Xs;
end;

function TDetailView.PosAt(X, Y: Integer): TDPos;
var
  i, c: Integer;
  Xs: TIntegerDynArray;
begin
  Result.Line := 0; Result.Col := 0;
  if Length(FLines) = 0 then Exit;
  Y := Y + FOffY; X := X + FOffX;
  i := High(FLines);
  for c := 0 to High(FLines) do
    if Y < FLines[c].Y + FLines[c].H then begin i := c; Break; end;
  if Y < FLines[0].Y then i := 0;
  Result.Line := i;
  Xs := LineXs(i);
  Result.Col := High(Xs);
  for c := 0 to High(Xs) - 1 do
    if X < (Xs[c] + Xs[c + 1]) div 2 then begin Result.Col := c; Break; end;
end;

procedure TDetailView.Order(out A, B: TDPos);
begin
  if (FSelA.Line < FSelB.Line) or ((FSelA.Line = FSelB.Line) and (FSelA.Col <= FSelB.Col)) then
    begin A := FSelA; B := FSelB; end
  else
    begin A := FSelB; B := FSelA; end;
end;

function TDetailView.HasSelection: Boolean;
begin
  Result := FHasSel and ((FSelA.Line <> FSelB.Line) or (FSelA.Col <> FSelB.Col));
end;

function TDetailView.SelectedText: String;
var
  A, B: TDPos;
  i, C1, C2: Integer;
begin
  Result := '';
  if not HasSelection then Exit;
  Order(A, B);
  for i := A.Line to B.Line do
    begin
    C1 := 0; C2 := UTF8Length(FLines[i].Plain);
    if i = A.Line then C1 := A.Col;
    if i = B.Line then C2 := B.Col;
    if i > A.Line then Result := Result + LineEnding;
    Result := Result + UTF8Copy(FLines[i].Plain, C1 + 1, C2 - C1);
    end;
end;

procedure TDetailView.PaintContent(B: TBGRABitmap);
var
  i, k, X, Y, C1, C2: Integer;
  AName: String;
  Pt: Double;
  Bold, Ital, Sel: Boolean;
  Col: Integer;
  A, E: TDPos;
  Xs: TIntegerDynArray;
begin
  Sel := HasSelection;
  if Sel then Order(A, E);
  for i := 0 to High(FLines) do
    begin
    Y := FLines[i].Y - FOffY;
    if (Y + FLines[i].H < 0) or (Y > Height) then Continue;
    if Sel and (i >= A.Line) and (i <= E.Line) then
      begin
      Xs := LineXs(i);
      C1 := 0; C2 := High(Xs);
      if i = A.Line then C1 := A.Col;
      if i = E.Line then C2 := E.Col;
      B.FillRect(Xs[C1] - FOffX, Y, Xs[C2] - FOffX + IfThen(i < E.Line, S_(4), 0), Y + FLines[i].H, RGBPix(CSelBg), dmSet);
      end;
    X := S_(6) - FOffX;
    for k := 0 to High(FLines[i].Segs) do
      begin
      StyleOf(FLines[i].Segs[k].St, AName, Pt, Bold, Ital, Col);
      SetFont(B, AName, Pt, Bold, Ital);
      B.TextOut(X, Y, FLines[i].Segs[k].Txt, RGBPix(Col));
      Inc(X, B.TextSize(FLines[i].Segs[k].Txt).cx);
      end;
    end;
end;

function IsWordCh(const S: String; P: Integer): Boolean;
begin
  Result := (P >= 1) and (P <= Length(S)) and ((S[P] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) or (S[P] >= #128));
end;

procedure TDetailView.ContentMouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  P: TDPos;
  S: String;
  C1, C2, n: Integer;
begin
  if Button <> mbLeft then Exit;
  P := PosAt(X, Y);
  if ssDouble in Shift then
    begin
    { a double click selects the word }
    S := UTF8Copy(FLines[P.Line].Plain, 1, MaxInt);
    n := UTF8Length(S);
    C1 := P.Col; C2 := P.Col;
    while (C1 > 0) and IsWordCh(UTF8Copy(S, C1, 1), 1) do Dec(C1);
    while (C2 < n) and IsWordCh(UTF8Copy(S, C2 + 1, 1), 1) do Inc(C2);
    FSelA.Line := P.Line; FSelA.Col := C1;
    FSelB.Line := P.Line; FSelB.Col := C2;
    FHasSel := True;
    FDragging := False;
    end
  else
    begin
    FSelA := P; FSelB := P;
    FHasSel := True;
    FDragging := True;
    end;
  DiscardBitmap;
end;

procedure TDetailView.ContentMouseMove(Shift: TShiftState; X, Y: Integer);
begin
  Cursor := crIBeam;
  if FDragging and (ssLeft in Shift) then
    begin
    FSelB := PosAt(X, Y);
    DiscardBitmap;
    end;
end;

procedure TDetailView.ContentMouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDragging := False;
end;

{ ================================================================== TMainForm }

constructor TMainForm.Create(TheOwner: TComponent);
var
  Item: TMenuItem;
begin
  inherited CreateNew(TheOwner);
  Scaled := False;
  Sc := Max(1.0, Screen.PixelsPerInch / 96);
  ResolveFonts;
  try
    Application.Icon.LoadFromResourceName(HInstance, 'MAINICON');
    Icon.Assign(Application.Icon);
  except
    { no built-in icon: the window keeps the default one }
  end;
  Caption := 'SSH Connect GUI';
  Color := clWhite;
  Width := S_(1000); Height := S_(700);
  Constraints.MinWidth := S_(680);
  Constraints.MinHeight := S_(420);
  Position := poScreenCenter;
  KeyPreview := True;
  DoubleBuffered := True;

  BtnReload := TFlatButton.Create(Self);
  BtnReload.Parent := Self;
  BtnReload.SetCaption('Reload');
  BtnReload.OnClick := @ReloadClick;
  BtnConfig := TFlatButton.Create(Self);
  BtnConfig.Parent := Self;
  BtnConfig.SetCaption('Config…');
  BtnConfig.OnClick := @ConfigClick;
  BtnEdit := TFlatButton.Create(Self);
  BtnEdit.Parent := Self;
  BtnEdit.SetCaption('Edit');
  BtnEdit.OnClick := @EditClick;

  FilterFrame := TPanel.Create(Self);
  FilterFrame.Parent := Self;
  FilterFrame.BevelOuter := bvNone;
  FilterFrame.Color := RGBColor_(CLine);
  FilterInner := TPanel.Create(Self);
  FilterInner.Parent := FilterFrame;
  FilterInner.BevelOuter := bvNone;
  FilterInner.Color := clWhite;
  FilterEd := TEdit.Create(Self);
  FilterEd.Parent := FilterInner;
  FilterEd.BorderStyle := bsNone;
  FilterEd.Color := clWhite;
  FilterEd.OnChange := @FilterChange;

  Hosts := THostList.Create(Self);
  Hosts.Parent := Self;
  Hosts.OnSelect := @HostSelected;
  Hosts.OnConnect := @HostConnect;
  Hosts.OnToggle := @GroupToggled;

  StatusLbl := TLabel.Create(Self);
  StatusLbl.Parent := Self;
  StatusLbl.AutoSize := False;
  StatusLbl.Alignment := taCenter;
  StatusLbl.Layout := tlCenter;
  StatusLbl.Caption := 'Config: (none)';
  BtnConnect := TFlatButton.Create(Self);
  BtnConnect.Parent := Self;
  BtnConnect.SetCaption('Connect');
  BtnConnect.OnClick := @ConnectClick;
  BtnConnect.Enabled := False;

  BtnMenu := TFlatButton.Create(Self);
  BtnMenu.Parent := Self;
  BtnMenu.Hamburger := True;
  BtnMenu.OnClick := @MenuClick;
  MainMenu_ := TPopupMenu.Create(Self);
  Item := TMenuItem.Create(MainMenu_);
  Item.Caption := 'About mk_ssh';
  Item.OnClick := @AboutClick;
  MainMenu_.Items.Add(Item);
  Item := TMenuItem.Create(MainMenu_);
  Item.Caption := '-';
  MainMenu_.Items.Add(Item);
  Item := TMenuItem.Create(MainMenu_);
  Item.Caption := 'Quit';
  Item.ShortCut := ShortCut(VK_Q, [ssCtrl]);
  Item.OnClick := @QuitClick;
  MainMenu_.Items.Add(Item);

  DetailFrame := TPanel.Create(Self);
  DetailFrame.Parent := Self;
  DetailFrame.BevelOuter := bvNone;
  DetailFrame.Color := RGBColor_(CLine);
  Details := TDetailView.Create(Self);
  Details.Parent := DetailFrame;

  StatusTimer := TTimer.Create(Self);
  StatusTimer.Enabled := False;
  StatusTimer.OnTimer := @StatusTick;
  WatchTimer := TTimer.Create(Self);
  WatchTimer.Interval := 1000;
  WatchTimer.OnTimer := @WatchTick;

  OnResize := @FormResizeEv;
  OnMouseWheel := @FormWheel;
  OnKeyDown := @FormKeyDownEv;
  OnClose := @FormCloseEv;

  Details.SetMessage('Select a host…');
  DoLayout;
  LoadInto('', False);
  WatchTimer.Enabled := True;
  TryOptions;
end;

destructor TMainForm.Destroy;
begin
  Cfg.Free;
  inherited Destroy;
end;

{ the places of the Tk version: 15 pixel margins, a 320 pixel sidebar, 10 above and 15 below }
procedure TMainForm.DoLayout;
var
  M, SideW, X0, W, H, TopY, BtnH, BW, EdH: Integer;
begin
  M := S_(15); SideW := S_(320);
  W := ClientWidth; H := ClientHeight;
  TopY := S_(10);
  BtnH := S_(31);
  X0 := M + SideW + M + M;                                   { the right panel }

  BtnReload.SetBounds(M, TopY, BtnReload.IdealWidth(0), BtnH);
  BtnConfig.SetBounds(BtnReload.Left + BtnReload.Width + S_(10), TopY, BtnConfig.IdealWidth(0), BtnH);
  BtnEdit.SetBounds(BtnConfig.Left + BtnConfig.Width + S_(10), TopY, BtnEdit.IdealWidth(0), BtnH);

  FilterFrame.SetBounds(M, TopY + BtnH + S_(10), SideW, S_(31));
  EdH := FilterEd.Height;
  FilterInner.SetBounds(1, 1, FilterFrame.Width - 2, FilterFrame.Height - 2);
  FilterEd.SetBounds(S_(5), (FilterInner.Height - EdH) div 2, FilterInner.Width - S_(10), EdH);
  Hosts.SetBounds(M, FilterFrame.Top + FilterFrame.Height + S_(4), SideW, H - M - (FilterFrame.Top + FilterFrame.Height + S_(4)));

  BW := BtnConnect.IdealWidth(12);
  BtnMenu.SetBounds(W - M - BtnH, TopY, BtnH, BtnH);
  BtnConnect.SetBounds(BtnMenu.Left - S_(10) - BW, TopY, BW, BtnH);
  StatusLbl.SetBounds(X0, TopY, Max(10, BtnConnect.Left - S_(20) - X0), BtnH);
  DetailFrame.SetBounds(X0, TopY + BtnH + S_(10), Max(10, W - M - X0), H - M - (TopY + BtnH + S_(10)));
  Details.SetBounds(1, 1, DetailFrame.Width - 2, DetailFrame.Height - 2);
end;

procedure TMainForm.FormResizeEv(Sender: TObject);
begin
  DoLayout;
end;

{ the wheel scrolls the host list wherever the mouse is, except over the details (which scroll themselves) }
procedure TMainForm.FormWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Hosts.ScrollDelta(0, -Sign(WheelDelta) * Max(S_(18), Hosts.Height div 10));
  Handled := True;
end;

procedure TMainForm.FormKeyDownEv(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  { the standard quit keys: Ctrl+Q and Ctrl+W (Alt+F4 is the window manager's) }
  if (ssCtrl in Shift) and ((Key = VK_Q) or (Key = VK_W)) then
    begin
    Key := 0;
    Close;
    Exit;
    end;
  if (Key = VK_C) and (ssCtrl in Shift) and Details.HasSelection and not FilterEd.Focused then
    begin
    Clipboard.AsText := Details.SelectedText;
    Key := 0;
  end;
end;

procedure TMainForm.FormCloseEv(Sender: TObject; var CloseAction: TCloseAction);
begin
  WatchTimer.Enabled := False;
end;

procedure TMainForm.ErrorBox(const Title, Msg: String);
begin
  Application.MessageBox(PChar(Msg), PChar(Title), MB_OK or MB_ICONERROR);
end;

{ ------------------------------------------------------------------ status }

procedure TMainForm.ReloadStatusText;
begin
  StatusLbl.Font.Color := clBlack;
  if ConfigPath <> '' then StatusLbl.Caption := 'Config: ' + ConfigPath else StatusLbl.Caption := 'Config: (none)';
end;

procedure TMainForm.SetStatus(const Msg: String; Duration: Integer);
begin
  StatusLbl.Caption := Msg;
  StatusLbl.Font.Color := RGBColor_(CRed);
  StatusTimer.Enabled := False;
  if Duration > 0 then
    begin
    StatusTimer.Interval := Duration;
    StatusTimer.Enabled := True;
    end;
end;

procedure TMainForm.StatusTick(Sender: TObject);
begin
  StatusTimer.Enabled := False;
  ReloadStatusText;
end;

{ ------------------------------------------------------------------ config }

procedure TMainForm.SetConfig(NewCfg: TSshConfig; const Resolved: String);
begin
  if NewCfg <> Cfg then
    begin
    Cfg.Free;
    Cfg := NewCfg;
    end;
  ConfigPath := Resolved;
  StatusLbl.Font.Color := clBlack;
  StatusLbl.Caption := 'Config: ' + Resolved;
  HostArr := ListHosts(Cfg);
end;

{ load a config (Path '' = the default); Reload keeps the selection when the host still exists }
procedure TMainForm.LoadInto(const Path: String; Reload: Boolean);
var
  NewCfg: TSshConfig;
  Resolved: String;
  i: Integer;
  Found: Boolean;
begin
  NewCfg := nil;
  try
    if Reload and (Path = '') and (ConfigPath <> '') then NewCfg := LoadConfig(ConfigPath, Resolved)
    else NewCfg := LoadConfig(Path, Resolved);
    SetConfig(NewCfg, Resolved);
    NewCfg := nil;
    if Reload then
      begin
      Found := False;
      for i := 0 to High(HostArr) do
        if HostArr[i].Name = SelectedHost then Found := True;
      if Found then PreviewHost(SelectedHost)
      else
        begin
        SelectedHost := '';
        BtnConnect.Enabled := False;
        ShowMessage_('Select a host…');
        end;
      end
    else
      begin
      SelectedHost := '';
      BtnConnect.Enabled := False;
      ShowMessage_('Select a host…');
      end;
    Hosts.Selected := SelectedHost;
    RenderHosts;
  except
    on E: Exception do
      begin
      NewCfg.Free;
      if Reload then ErrorBox('Error', 'Failed to reload config: ' + E.Message)
      else ErrorBox('Error', 'Failed to load config: ' + E.Message);
    end;
  end;
end;

procedure TMainForm.ReloadClick(Sender: TObject);
begin
  LoadInto('', True);
end;

procedure TMainForm.ConfigClick(Sender: TObject);
var
  D: TOpenDialog;
  Dir: String;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Title := 'Select SSH config file';
    D.Filter := 'SSH Config|*.config;*.conf;*|All files|*';
    Dir := ExpandHome('~') + PathDelim + '.ssh';
    if DirectoryExists(Dir) then D.InitialDir := Dir;
    if not D.Execute then Exit;
    LoadInto(D.FileName, False);
  finally
    D.Free;
  end;
end;

procedure TMainForm.EditClick(Sender: TObject);
begin
  if ConfigPath = '' then
    begin
    Application.MessageBox('No configuration file is currently loaded.', 'No Config', MB_OK or MB_ICONWARNING);
    Exit;
  end;
  try
    if not OpenDocument(ConfigPath) then raise Exception.Create('no program is set to open ' + ConfigPath);
  except
    on E: Exception do ErrorBox('Error', 'Failed to open editor: ' + E.Message);
  end;
end;

{ Reload when the file changes on disk (polled once a second, like the original's watcher thread) }
procedure TMainForm.WatchTick(Sender: TObject);
var
  T: TDateTime;
begin
  if (ConfigPath <> '') and FileExists(ConfigPath) and FileAge(ConfigPath, T) then
    begin
    if (LastMTimePath = ConfigPath) and (T <> LastMTime) then
      begin
      LastMTime := T;
      LoadInto('', True);
      end;
    LastMTimePath := ConfigPath;
    LastMTime := T;
    end
  else LastMTimePath := '';
end;

{ ------------------------------------------------------------------ host list }

procedure TMainForm.RenderHosts;
begin
  Hosts.Rebuild(HostArr, FilterEd.Text, OpenGroup);
end;

procedure TMainForm.FilterChange(Sender: TObject);
begin
  RenderHosts;
end;

procedure TMainForm.GroupToggled(const AName: String);
begin
  if OpenGroup <> AName then OpenGroup := AName else OpenGroup := '';
  RenderHosts;
end;

procedure TMainForm.HostSelected(const AName: String);
begin
  SelectedHost := AName;
  BtnConnect.Enabled := True;
  Hosts.Selected := AName;
  PreviewHost(AName);
end;

procedure TMainForm.HostConnect(const AName: String);
begin
  if Cfg = nil then Exit;
  try
    SetStatus('Launching connection to ' + AName + '...');
    LaunchSsh(AName, Cfg, ConfigPath);
  except
    on E: Exception do ErrorBox('Error', 'Failed to launch SSH: ' + E.Message);
  end;
end;

{ the three line menu: a pop-up under the button, its right edge on the button's }
procedure TMainForm.MenuClick(Sender: TObject);
var
  P: TPoint;
begin
  P := ClientToScreen(Point(BtnMenu.Left, BtnMenu.Top + BtnMenu.Height));
  MainMenu_.Popup(P.X, P.Y);
end;

procedure TMainForm.QuitClick(Sender: TObject);
begin
  Close;
end;

procedure TMainForm.AboutClick(Sender: TObject);
begin
  AboutDialog(Self, MkVersion);
end;

procedure TMainForm.ConnectClick(Sender: TObject);
begin
  if SelectedHost <> '' then HostConnect(SelectedHost);
end;

{ ------------------------------------------------------------------ details }

procedure TMainForm.ShowMessage_(const Msg: String);
begin
  Details.SetMessage(Msg);
end;

procedure TMainForm.PreviewHost(const Host: String);
var
  Eff: TSshOptions;
  Node: TSshNode;
  Keys: TStringList;
  i, k: Integer;
  V: String;
  Opt: TSshOption;
begin
  if Cfg = nil then Exit;
  Eff := nil;
  try
    Eff := Cfg.GetConfigForHost(Host);
    Node := Cfg.FindHostNode(Host);
    Details.Clear;
    if Node <> nil then
      begin
      Details.Add('Host: ' + Host, dsHeader); Details.NewLine;
      Details.NewLine;
      Details.Add('Defined at:', dsKey); Details.NewLine;
      Details.Add(Node.SourceFile + ':' + IntToStr(Node.SourceLine), dsMeta); Details.NewLine;
      V := '';
      for k := 0 to High(Node.Patterns) do
        begin
        if k > 0 then V := V + ' ';
        V := V + Node.Patterns[k];
        end;
      Details.Add('Host pattern: ' + V, dsMeta); Details.NewLine;
      Details.NewLine;
      end;
    { the keys in sorted order }
    Keys := TStringList.Create;
    try
      Keys.CaseSensitive := True;
      for i := 0 to Eff.Count - 1 do Keys.Add(Eff.Items[i].Key);
      Keys.Sort;
      for i := 0 to Keys.Count - 1 do
        begin
        Opt := Eff.Items[Eff.IndexOf(Keys[i])];
        V := '';
        for k := 0 to High(Opt.Vals) do
          begin
          if k > 0 then V := V + ' ';
          V := V + Opt.Vals[k];
          end;
        Details.Add(Keys[i] + ': ', dsKey);
        Details.Add(V, dsVal);
        Details.NewLine;
        end;
    finally
      Keys.Free;
    end;
    if (Eff.Count = 0) and (Node = nil) then Details.Add('(no directives)', dsVal);
    Details.Finish;
  except
    on E: ESshUnsupported do
      ShowMessage_('Preview not available for this host.' + #10 + E.Message + #10 + #10 +
        'Connect will hand this host to ssh with the selected config file, which can evaluate it fully.');
    on E: Exception do
      ShowMessage_('Error: ' + E.Message);
  end;
  Eff.Free;
end;

{ options for trying it out: --config FILE, --open GROUP, --filter TEXT, --select HOST, --size W H }
procedure TMainForm.TryOptions;
var
  i: Integer;
begin
  i := 1;
  while i <= ParamCount do
    begin
    if (ParamStr(i) = '--config') and (i < ParamCount) then begin Inc(i); LoadInto(ParamStr(i), False); end
    else if (ParamStr(i) = '--open') and (i < ParamCount) then begin Inc(i); OpenGroup := ParamStr(i); RenderHosts; end
    else if (ParamStr(i) = '--filter') and (i < ParamCount) then begin Inc(i); FilterEd.Text := ParamStr(i); end
    else if (ParamStr(i) = '--select') and (i < ParamCount) then begin Inc(i); HostSelected(ParamStr(i)); end
    else if (ParamStr(i) = '--size') and (i + 1 < ParamCount) then
      begin
      Width := S_(StrToIntDef(ParamStr(i + 1), 1000)); Height := S_(StrToIntDef(ParamStr(i + 2), 700)); Inc(i, 2);
      end;
    Inc(i);
    end;
end;

initialization
  Meter := TBGRABitmap.Create(1, 1);

finalization
  Meter.Free;

end.
