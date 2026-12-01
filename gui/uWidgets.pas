unit uWidgets;
{$mode objfpc}{$H+}
{ The look of the original mk_ssh window, drawn with BGRABitmap: colors, flat buttons, and a scrolled view with thin
  overlay scrollbars (a pill shaped thumb on the edge, hidden when everything fits). }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, Math, LCLType,
  BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen;

const
  { the colors of the Tk version }
  ClWhite_ = $FFFFFF;
  CRed = $660000;          { buttons, headers: #660000 as RGB }
  CNavy = $132E59;         { group names, keys }
  CSelect = $0078D4;       { selected host }
  CHover = $F0F4FF;        { host under the mouse }
  CLine = $D0D0D0;         { frames }
  CHilite = $D9D9D9;       { the thin edge around a Tk button }
  CText = $333333;
  CMuted = $666666;
  CThumb = $C8CCD4;
  CThumbActive = $9AA0A8;
  CActiveBg = $ECECEC;     { a Tk button under the mouse }
  CDisabledFg = $A3A3A3;
  CSelBg = $C3C3C3;        { selected text }

  BarThickness = 10;       { of the overlay scrollbars }
  BarMinThumb = 24;
  BtnRadius = 5;           { corner radius of the buttons }

var
  Sc: Double = 1.0;        { screen scale: PixelsPerInch / 96 }
  SegoeName: String = 'Segoe UI';     { the Tk version's fonts; on a system without them what fontconfig would use }
  MonoName: String = 'Consolas';

procedure ResolveFonts;

function S_(N: Integer): Integer;                 { 96 dpi pixels scaled to this screen }
function PtPx(Pt: Double): Integer;               { a point size as pixels (Tk: 11 pt = 14.67 px at 96 dpi) }
function RGBPix(C: Integer): TBGRAPixel;          { $RRGGBB as a pixel }
function RGBColor_(C: Integer): TColor;
procedure SetFont(B: TBGRABitmap; const AName: String; APt: Double; Bold, Ital: Boolean);
function LineH(B: TBGRABitmap; const AName: String; APt: Double; Bold, Ital: Boolean): Integer;
function TextW(B: TBGRABitmap; const AName: String; APt: Double; Bold: Boolean; const S: String): Integer;

type
  { a flat Tk like button: dark red, white bold text, a thin light edge, light gray when the mouse is over it }
  TFlatButton = class(TBGRAVirtualScreen)
  private
    FCaption: String;
    FHot, FDown, FHamburger: Boolean;
    procedure DoRedraw(Sender: TObject; Bmp: TBGRABitmap);
  protected
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure SetEnabled(Value: Boolean); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetCaption(const ACaption: String);
    function IdealWidth(MinChars: Integer): Integer;
    property Caption_: String read FCaption;
    property Hamburger: Boolean read FHamburger write FHamburger;     { three lines instead of a caption }
  end;

  { a view on a content larger than itself, scrolled by the wheel, the keys and the thin overlay scrollbars }
  TThinScrollView = class(TBGRAVirtualScreen)
  private
    FDragV, FDragH, FHotV, FHotH: Boolean;
    FDragAnchor: Integer;
    FDragFirst: Double;
    procedure DoRedraw(Sender: TObject; Bmp: TBGRABitmap);
    function VNeeded: Boolean;
    function HNeeded: Boolean;
    function VThumb(out Start, Len: Integer): Double;   { Result: the track length left for the thumb }
    function HThumb(out Start, Len: Integer): Double;
    procedure PaintBars(B: TBGRABitmap);
    procedure PaintPill(B: TBGRABitmap; X0, Y0, X1, Y1: Single; Active: Boolean);
  protected
    FOffX, FOffY, FContentW, FContentH: Integer;
    FBg: TBGRAPixel;
    FWheelY: Integer;          { pixels per wheel notch, 0: a tenth of the view like a Tk canvas }
    procedure PaintContent(B: TBGRABitmap); virtual;
    procedure ContentMouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); virtual;
    procedure ContentMouseMove(Shift: TShiftState; X, Y: Integer); virtual;
    procedure ContentMouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); virtual;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    function InBar(X, Y: Integer): Boolean;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetContentSize(W, H: Integer);
    procedure ScrollTo(X, Y: Integer);
    procedure ScrollDelta(DX, DY: Integer);
    property OffY: Integer read FOffY;
    property OffX: Integer read FOffX;
  end;

implementation

uses
  Process;


{ a font name the screen has, else the family fontconfig substitutes for it (what Tk does), else the name itself }
function ResolveFont(const AName: String): String;
var
  Out_, F: String;
  p: Integer;
begin
  Result := AName;
  if Screen.Fonts.IndexOf(AName) >= 0 then Exit;
  {$IFDEF UNIX}
  if ExeSearch('fc-match', GetEnvironmentVariable('PATH')) <> '' then
    if RunCommand('fc-match', ['-f', '%{family}', AName], Out_) then
      begin
      F := Trim(Out_);
      p := Pos(',', F);
      if p > 0 then F := Copy(F, 1, p - 1);
      if (F <> '') and (Screen.Fonts.IndexOf(F) >= 0) then Result := F;
      end;
  {$ENDIF}
end;

procedure ResolveFonts;
begin
  SegoeName := ResolveFont('Segoe UI');
  MonoName := ResolveFont('Consolas');
end;

function S_(N: Integer): Integer;
begin
  Result := Round(N * Sc);
end;

function PtPx(Pt: Double): Integer;
begin
  Result := Round(Pt * Screen.PixelsPerInch / 72);
end;

function RGBPix(C: Integer): TBGRAPixel;
begin
  Result := BGRA((C shr 16) and $FF, (C shr 8) and $FF, C and $FF);
end;

function RGBColor_(C: Integer): TColor;
begin
  Result := RGBToColor((C shr 16) and $FF, (C shr 8) and $FF, C and $FF);
end;

procedure SetFont(B: TBGRABitmap; const AName: String; APt: Double; Bold, Ital: Boolean);
begin
  B.FontQuality := fqFineAntialiasing;
  B.FontName := AName;
  B.FontHeight := PtPx(APt);
  B.FontStyle := [];
  if Bold then B.FontStyle := B.FontStyle + [fsBold];
  if Ital then B.FontStyle := B.FontStyle + [fsItalic];
end;

function LineH(B: TBGRABitmap; const AName: String; APt: Double; Bold, Ital: Boolean): Integer;
begin
  SetFont(B, AName, APt, Bold, Ital);
  Result := B.TextSize('Hg').cy;
end;

function TextW(B: TBGRABitmap; const AName: String; APt: Double; Bold: Boolean; const S: String): Integer;
begin
  SetFont(B, AName, APt, Bold, False);
  Result := B.TextSize(S).cx;
end;

{ ------------------------------------------------------------------ TFlatButton }

constructor TFlatButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  Cursor := crDefault;
  Height := S_(31);
  ControlStyle := ControlStyle + [csOpaque];
end;

procedure TFlatButton.SetCaption(const ACaption: String);
begin
  FCaption := ACaption;
  DiscardBitmap;
end;

function TFlatButton.IdealWidth(MinChars: Integer): Integer;
var
  B: TBGRABitmap;
begin
  B := TBGRABitmap.Create(1, 1);
  try
    Result := TextW(B, SegoeName, 11, True, FCaption) + S_(25);
    if MinChars > 0 then Result := Max(Result, TextW(B, SegoeName, 11, True, '0') * MinChars + S_(25));
  finally
    B.Free;
  end;
end;

procedure TFlatButton.DoRedraw(Sender: TObject; Bmp: TBGRABitmap);
var
  Bg, Fg, LW, LH, Gap, X0, Y0, k: Integer;
  Sz: TSize;
begin
  Bg := CRed; Fg := ClWhite_;
  if not Enabled then Fg := CDisabledFg
  else if FHot or FDown then begin Bg := CActiveBg; Fg := 0; end;
  { subtle rounded corners: the thin light edge (the Tk highlight) under the fill, both antialiased }
  Bmp.Fill(RGBPix(ClWhite_));
  Bmp.FillRoundRectAntialias(0, 0, Width, Height, S_(BtnRadius), S_(BtnRadius), RGBPix(CHilite));
  Bmp.FillRoundRectAntialias(1, 1, Width - 1, Height - 1, S_(BtnRadius) - 1, S_(BtnRadius) - 1, RGBPix(Bg));
  if FHamburger then
    begin
    LW := S_(16); LH := Max(2, S_(2)); Gap := S_(4);
    X0 := (Width - LW) div 2;
    Y0 := (Height - (3 * LH + 2 * Gap)) div 2;
    for k := 0 to 2 do
      Bmp.FillRoundRectAntialias(X0, Y0 + k * (LH + Gap), X0 + LW, Y0 + k * (LH + Gap) + LH, LH / 2, LH / 2, RGBPix(Fg));
    Exit;
    end;
  SetFont(Bmp, SegoeName, 11, True, False);
  Sz := Bmp.TextSize(FCaption);
  Bmp.TextOut((Width - Sz.cx) div 2, (Height - Sz.cy) div 2, FCaption, RGBPix(Fg));
end;

procedure TFlatButton.MouseEnter;
begin
  inherited;
  FHot := True;
  DiscardBitmap;
end;

procedure TFlatButton.MouseLeave;
begin
  inherited;
  FHot := False;
  FDown := False;
  DiscardBitmap;
end;

procedure TFlatButton.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then begin FDown := True; DiscardBitmap; end;
end;

procedure TFlatButton.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDown := False;
  DiscardBitmap;
  inherited;     { fires OnClick }
end;

procedure TFlatButton.SetEnabled(Value: Boolean);
begin
  inherited SetEnabled(Value);
  DiscardBitmap;
end;

{ ------------------------------------------------------------------ TThinScrollView }

constructor TThinScrollView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  FBg := RGBPix(ClWhite_);
  ControlStyle := ControlStyle + [csOpaque];
end;

procedure TThinScrollView.PaintContent(B: TBGRABitmap);
begin
end;

procedure TThinScrollView.ContentMouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
end;

procedure TThinScrollView.ContentMouseMove(Shift: TShiftState; X, Y: Integer);
begin
end;

procedure TThinScrollView.ContentMouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
end;

function TThinScrollView.VNeeded: Boolean;
begin
  Result := FContentH > Height;
end;

function TThinScrollView.HNeeded: Boolean;
begin
  Result := FContentW > Width;
end;

{ thumb position and length (pixels along the bar); Result is the free track, length of the bar minus the thumb }
function TThinScrollView.VThumb(out Start, Len: Integer): Double;
var
  Span: Double;
begin
  Span := Height / Max(FContentH, 1);
  Len := Max(Round(Span * Height), S_(BarMinThumb));
  if Len > Height then Len := Height;
  Result := Max(Height - Len, 1);
  if FContentH > Height then Start := Round(FOffY / (FContentH - Height) * Result) else Start := 0;
end;

function TThinScrollView.HThumb(out Start, Len: Integer): Double;
var
  Span: Double;
begin
  Span := Width / Max(FContentW, 1);
  Len := Max(Round(Span * Width), S_(BarMinThumb));
  if Len > Width then Len := Width;
  Result := Max(Width - Len, 1);
  if FContentW > Width then Start := Round(FOffX / (FContentW - Width) * Result) else Start := 0;
end;

function TThinScrollView.InBar(X, Y: Integer): Boolean;
begin
  Result := (VNeeded and (X >= Width - S_(BarThickness))) or (HNeeded and (Y >= Height - S_(BarThickness)));
end;

procedure TThinScrollView.PaintPill(B: TBGRABitmap; X0, Y0, X1, Y1: Single; Active: Boolean);
var
  C: TBGRAPixel;
begin
  if Active then C := RGBPix(CThumbActive) else C := RGBPix(CThumb);
  B.FillRoundRectAntialias(X0, Y0, X1, Y1, (Min(X1 - X0, Y1 - Y0)) / 2, (Min(X1 - X0, Y1 - Y0)) / 2, C);
end;

procedure TThinScrollView.PaintBars(B: TBGRABitmap);
var
  T, St, Ln, Inset: Integer;
begin
  T := S_(BarThickness);
  Inset := S_(2);
  if VNeeded then
    begin
    B.FillRect(Width - T, 0, Width, Height, FBg, dmSet);
    VThumb(St, Ln);
    PaintPill(B, Width - T + Inset, St, Width - Inset, St + Ln, FHotV or FDragV);
    end;
  if HNeeded then
    begin
    B.FillRect(0, Height - T, Width, Height, FBg, dmSet);
    HThumb(St, Ln);
    PaintPill(B, St, Height - T + Inset, St + Ln, Height - Inset, FHotH or FDragH);
    end;
end;

procedure TThinScrollView.DoRedraw(Sender: TObject; Bmp: TBGRABitmap);
begin
  Bmp.Fill(FBg);
  PaintContent(Bmp);
  PaintBars(Bmp);
end;

procedure TThinScrollView.SetContentSize(W, H: Integer);
begin
  FContentW := W;
  FContentH := H;
  FOffY := Max(0, Min(FOffY, FContentH - Height));
  FOffX := Max(0, Min(FOffX, FContentW - Width));
  DiscardBitmap;
end;

procedure TThinScrollView.ScrollTo(X, Y: Integer);
begin
  X := Max(0, Min(X, FContentW - Width));
  Y := Max(0, Min(Y, FContentH - Height));
  if (X <> FOffX) or (Y <> FOffY) then
    begin
    FOffX := X; FOffY := Y;
    DiscardBitmap;
    end;
end;

procedure TThinScrollView.ScrollDelta(DX, DY: Integer);
begin
  ScrollTo(FOffX + DX, FOffY + DY);
end;

procedure TThinScrollView.Resize;
begin
  inherited Resize;
  FOffY := Max(0, Min(FOffY, FContentH - Height));
  FOffX := Max(0, Min(FOffX, FContentW - Width));
end;

procedure TThinScrollView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  St, Ln: Integer;
  Track: Double;
  T: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  T := S_(BarThickness);
  if (Button = mbLeft) and VNeeded and (X >= Width - T) then
    begin
    Track := VThumb(St, Ln);
    if (Y >= St) and (Y <= St + Ln) then
      begin
      FDragV := True; FDragAnchor := Y; FDragFirst := FOffY;
      end
    else
      ScrollTo(FOffX, Round((Y - Ln / 2) / Track * (FContentH - Height)));      { jump: the thumb centers on the click }
    DiscardBitmap;
    Exit;
    end;
  if (Button = mbLeft) and HNeeded and (Y >= Height - T) then
    begin
    Track := HThumb(St, Ln);
    if (X >= St) and (X <= St + Ln) then
      begin
      FDragH := True; FDragAnchor := X; FDragFirst := FOffX;
      end
    else
      ScrollTo(Round((X - Ln / 2) / Track * (FContentW - Width)), FOffY);
    DiscardBitmap;
    Exit;
    end;
  ContentMouseDown(Button, Shift, X, Y);
end;

procedure TThinScrollView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  St, Ln: Integer;
  Track: Double;
  HV, HH: Boolean;
  T: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  T := S_(BarThickness);
  if FDragV then
    begin
    Track := VThumb(St, Ln);
    ScrollTo(FOffX, Round(FDragFirst + (Y - FDragAnchor) / Track * (FContentH - Height)));
    Exit;
    end;
  if FDragH then
    begin
    Track := HThumb(St, Ln);
    ScrollTo(Round(FDragFirst + (X - FDragAnchor) / Track * (FContentW - Width)), FOffY);
    Exit;
    end;
  HV := VNeeded and (X >= Width - T);
  HH := HNeeded and (Y >= Height - T) and not HV;
  if (HV <> FHotV) or (HH <> FHotH) then
    begin
    FHotV := HV; FHotH := HH;
    DiscardBitmap;
    end;
  if HV or HH then Cursor := crArrow else ContentMouseMove(Shift, X, Y);
end;

procedure TThinScrollView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if FDragV or FDragH then
    begin
    FDragV := False; FDragH := False;
    DiscardBitmap;
    inherited MouseUp(Button, Shift, X, Y);
    Exit;
    end;
  ContentMouseUp(Button, Shift, X, Y);
  inherited MouseUp(Button, Shift, X, Y);
end;

procedure TThinScrollView.MouseLeave;
begin
  inherited MouseLeave;
  if FHotV or FHotH then
    begin
    FHotV := False; FHotH := False;
    DiscardBitmap;
    end;
  ContentMouseMove([], -1, -1);
end;

function TThinScrollView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  Step: Integer;
begin
  Result := True;
  Step := Max(S_(18), Height div 10);
  if FWheelY > 0 then Step := FWheelY;
  if ssShift in Shift then
    ScrollDelta(-Sign(WheelDelta) * Max(S_(18), Width div 10), 0)
  else
    ScrollDelta(0, -Sign(WheelDelta) * Step);
end;

end.
