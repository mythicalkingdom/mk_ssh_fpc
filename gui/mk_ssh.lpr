program mk_ssh;
{$mode objfpc}{$H+}
{$IFDEF WINDOWS}{$APPTYPE GUI}{$ENDIF}      { a window program: without it Windows opens a console window next to it }
{ mk_ssh - pick a host from your OpenSSH config and connect to it in a terminal (Lazarus / LCL and BGRABitmap).
  The Free Pascal version of the Python / Tk mk_ssh, with the same look. }
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, uMain;

{$R *.res}

begin
  RequireDerivedFormResource := False;
  Application.Title := 'SSH Connect GUI';
  Application.Initialize;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
