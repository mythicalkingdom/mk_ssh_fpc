unit mkssh_version;
{$mode objfpc}{$H+}
{ The version of mk_ssh, the same as the Python version it continues.  tools/mkdeb.sh and installer/build-installer.bat read the
  constant below, so keep it as one line of the form name = 'number'; and do not write that pattern anywhere else in this file. }

interface

const
  MkVersion = '1.1.0';

implementation

end.
