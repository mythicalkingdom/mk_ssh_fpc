unit uAbout;
{$mode objfpc}{$H+}
{ the About window: name, version, logo, license, home page (like mkbible's) in the look of the main window }

interface

uses
  Classes, SysUtils, Graphics, Forms, Controls, StdCtrls, LCLType, LCLIntf, Math,
  BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uWidgets;

procedure AboutDialog(Owner: TForm; const Version: String);

implementation

{$I logo.inc}

type
  TAboutForm = class(TForm)
  public
    Logo: TBGRABitmap;
    procedure LogoRedraw(Sender: TObject; Bmp: TBGRABitmap);
    procedure CloseClick(Sender: TObject);
    procedure UrlClick(Sender: TObject);
    procedure KeyDownEv(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

procedure TAboutForm.LogoRedraw(Sender: TObject; Bmp: TBGRABitmap);
begin
  Bmp.Fill(RGBPix(ClWhite_));
  if Logo <> nil then Bmp.PutImage(0, 0, Logo, dmDrawWithTransparency);
end;

procedure TAboutForm.CloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TAboutForm.UrlClick(Sender: TObject);
begin
  OpenURL('https://github.com/mythicalkingdom/mk_ssh');
end;

procedure TAboutForm.KeyDownEv(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then ModalResult := mrCancel;
end;

function MakeLabel(D: TForm; const Cap: String; X, Y: Integer; Pt: Integer; Bold: Boolean; C: Integer): TLabel;
begin
  Result := TLabel.Create(D);
  Result.Parent := D;
  Result.Caption := Cap;
  Result.Left := S_(X);
  Result.Top := S_(Y);
  Result.Font.Name := SegoeName;
  Result.Font.Size := Pt;
  Result.Font.Color := RGBColor_(C);
  if Bold then Result.Font.Style := [fsBold];
end;

procedure AboutDialog(Owner: TForm; const Version: String);
var
  D: TAboutForm;
  Ms: TMemoryStream;
  Src: TBGRABitmap;
  Vs: TBGRAVirtualScreen;
  Lbl: TLabel;
  Btn: TFlatButton;
  W: Integer;
begin
  D := TAboutForm.CreateNew(Owner);
  try
    D.Scaled := False;
    D.Caption := 'About mk_ssh';
    D.BorderStyle := bsDialog;
    D.Position := poOwnerFormCenter;
    D.ClientWidth := S_(500);
    D.ClientHeight := S_(300);
    D.Color := clWhite;
    D.KeyPreview := True;
    D.OnKeyDown := @D.KeyDownEv;
    try
      D.Icon.Assign(Application.Icon);
    except
    end;

    MakeLabel(D, 'mk_ssh', 24, 24, 24, True, CRed);
    MakeLabel(D, 'Version ' + Version, 24, 78, 13, False, CText);

    { the logo, drawn smoothed to a fixed size }
    W := S_(110);
    Ms := TMemoryStream.Create;
    Src := TBGRABitmap.Create;
    try
      Ms.WriteBuffer(LogoPng[0], SizeOf(LogoPng));
      Ms.Position := 0;
      Src.LoadFromStream(Ms);
      D.Logo := Src.Resample(W, W, rmFineResample) as TBGRABitmap;
    finally
      Src.Free;
      Ms.Free;
    end;
    Vs := TBGRAVirtualScreen.Create(D);
    Vs.Parent := D;
    Vs.SetBounds(D.ClientWidth - S_(24) - W, S_(24), W, W);
    Vs.OnRedraw := @D.LogoRedraw;

    MakeLabel(D, 'Free software, GNU GPL version 3.', 24, 150, 11, False, CText);
    Lbl := MakeLabel(D, 'github.com/mythicalkingdom/mk_ssh', 24, 176, 11, False, CSelect);
    Lbl.Cursor := crHandPoint;
    Lbl.OnClick := @D.UrlClick;
    Lbl := MakeLabel(D, 'Pick a host from your OpenSSH config and connect in a terminal. ' +
      'The Free Pascal version of mk_ssh, drawn with BGRABitmap and BGRAControls on Lazarus.', 24, 212, 10, False, CMuted);
    Lbl.AutoSize := False;
    Lbl.WordWrap := True;
    Lbl.SetBounds(S_(24), S_(212), S_(452), S_(52));

    Btn := TFlatButton.Create(D);
    Btn.Parent := D;
    Btn.SetCaption('Close');
    Btn.SetBounds(D.ClientWidth - S_(24) - S_(100), S_(256), S_(100), S_(31));
    Btn.OnClick := @D.CloseClick;
    D.ShowModal;
  finally
    D.Logo.Free;
    D.Free;
  end;
end;

end.
