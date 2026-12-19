{$I Defines.inc}

unit VisCompBackup;

{******************************************************************************}
{* Visual Compare Far plugin                                                  *}
{* Copies of the files that are going to be changed, and names of long paths  *}
{******************************************************************************}

interface

  uses
    Windows,
    MixTypes,
    MixUtils,
    MixStrings,
    MixWinUtils;


  { Name for the Windows functions, without the limit of 260 characters }
  function LongName(const AName :TString) :TString;

  { AError - code of the error. GetLastError is not reliable after a function with strings }
  function MakeDirs(const AFolder :TString; var AError :DWORD) :Boolean;

  { Copies the file to the same folder, with .bak1, .bak2, ... after its name: the next number after the last one.
    Returns the name of the copy, '' - error }
  function BackupFile(const AFileName :TString; var AError :DWORD) :TString;


{******************************************************************************}
{******************************} implementation {******************************}
{******************************************************************************}

  uses
    MixDebug;


  function LongName(const AName :TString) :TString;
  begin
    Result := AName;
    if Copy(AName, 1, 4) = '\\?\' then
      Exit;
    if Copy(AName, 1, 2) = '\\' then
      Result := '\\?\UNC\' + Copy(AName, 3, MaxInt)
    else
    if Copy(AName, 2, 2) = ':\' then
      Result := '\\?\' + AName
    else
    if (Length(AName) = 2) and (AName[2] = ':') then
      Result := '\\?\' + AName + '\';
  end;


  function MakeDirs(const AFolder :TString; var AError :DWORD) :Boolean;
  var
    vFolder, vParent :TString;
  begin
    vFolder := RemoveBackSlash(AFolder);
    Result := WinFolderExists(LongName(vFolder));
    if Result then
      Exit;
    vParent := RemoveBackSlash(ExtractFilePath(vFolder));
    AError := ERROR_PATH_NOT_FOUND;
    if (vParent = '') or (Length(vParent) >= Length(vFolder)) then
      Exit;
    if not MakeDirs(vParent, AError) then
      Exit;
    Result := CreateDirectory(PTChar(LongName(vFolder)), nil);
    if not Result then begin
      AError := GetLastError;
      { Some other program could create it }
      Result := WinFolderExists(LongName(vFolder));
    end;
  end;


  function BackupFile(const AFileName :TString; var AError :DWORD) :TString;
  const
    cBackupExt = '.bak';
  var
    I, vNum, vLast :Integer;
    vHandle :THandle;
    vData :TWin32FindData;
    vPrefix, vName, vStr :TString;
  begin
    vPrefix := ExtractFileName(AFileName) + cBackupExt;

    vLast := 0;
    vHandle := FindFirstFile(PTChar(LongName(AFileName + cBackupExt + '*')), vData);
    if vHandle <> INVALID_HANDLE_VALUE then begin
      repeat
        vName := vData.cFileName;
        vStr := Copy(vName, Length(vPrefix) + 1, MaxInt);
        { The mask is also compared with short names }
        if (vStr = '') or (Length(vStr) > 9) or not StrEqual(Copy(vName, 1, Length(vPrefix)), vPrefix) then
          Continue;
        vNum := 0;
        for I := 1 to Length(vStr) do
          if (vStr[I] >= '0') and (vStr[I] <= '9') and (vNum >= 0) then
            vNum := vNum * 10 + Ord(vStr[I]) - Ord('0')
          else
            vNum := -1;
        if vNum > vLast then
          vLast := vNum;
      until not FindNextFile(vHandle, vData);
      Windows.FindClose(vHandle);
    end;

    for I := vLast + 1 to vLast + 100 do begin
      Result := AFileName + cBackupExt + Int2Str(I);
      if CopyFile(PTChar(LongName(AFileName)), PTChar(LongName(Result)), True) then
        Exit;
      AError := GetLastError;
      { Some other program could create it }
      if AError <> ERROR_FILE_EXISTS then
        Break;
    end;
    Result := '';
  end;


end.
