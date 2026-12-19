{$I Defines.inc}

unit VisCompCopy;

{******************************************************************************}
{* Visual Compare Far plugin                                                  *}
{* Copying of compared files and folders to the other side                    *}
{******************************************************************************}

interface

  uses
    Windows,
    MixTypes,
    MixUtils,
    MixStrings,
    MixFormat,
    MixClasses,
    MixWinUtils,

    Far_API,
    FarCtrl,

    VisCompCtrl,
    VisCompFiles;


  { Copies the items (Objects of AList, TCmpFileItem) to the side ATo, asks before that.
    False if nothing could be changed }
  function CopyItems(AComp :TComparator; AList :TStringList; ATo :Integer) :Boolean;


{******************************************************************************}
{******************************} implementation {******************************}
{******************************************************************************}

  uses
    VisCompBackup,
    MixDebug;


  const
    FILE_ATTRIBUTE_REPARSE_POINT = $00000400;


  type
    TItemsCopier = class(TBasis)
    public
      constructor CreateEx(AComp :TComparator; ATo :Integer);
      destructor Destroy; override;

      procedure AddItem(AItem :TCmpFileItem; AExplicit :Boolean);
      function Prompt(AList :TStringList) :Boolean;
      procedure Run;
      procedure UpdateItems(AList :TStringList);
      procedure ShowErrors;

    private
      FComp     :TComparator;
      FTo       :Integer;

      FSources  :TStringList;   { Names end with '\' for folders. Objects - items of the files, nil - found on disk }
      FDests    :TStringList;
      FCompare  :TStringList;   { Items to compare after copying }

      FFiles    :Integer;
      FFolders  :Integer;       { Folders to create }
      FReplace  :Integer;
      FNewer    :Integer;       { Replaced files that are newer than the copied ones }
      FLinks    :Integer;       { Skipped links to folders }

      FErrors   :Integer;
      FErrorStr :TString;

      function SideFolder(AGroup :TCmpFolder; AVer :Integer) :TString;
      procedure AddFile(const ASource, ADest :TString; AItem :TCmpFileItem);
      procedure AddFolder(const ADest :TString);
      procedure AddFromDisk(const ASource, ADest :TString);
      procedure SetError(const AName, AMess :TString);
      procedure CopyOne(const ASource, ADest :TString);
      procedure UpdateParents(AGroup :TCmpFolder);
      procedure UpdateItem(AItem :TCmpFileItem);
    end;


  function GetFileData(const AName :TString; var AData :TWin32FindData) :Boolean;
  var
    vHandle :THandle;
  begin
    vHandle := FindFirstFile(PTChar(LongName(AName)), AData);
    Result := vHandle <> INVALID_HANDLE_VALUE;
    if Result then
      Windows.FindClose(vHandle);
  end;


  constructor TItemsCopier.CreateEx(AComp :TComparator; ATo :Integer);
  begin
    Create;
    FComp := AComp;
    FTo := ATo;
    FSources := TStringList.Create;
    FDests := TStringList.Create;
    FCompare := TStringList.Create;
  end;


  destructor TItemsCopier.Destroy; {override;}
  begin
    FreeObj(FSources);
    FreeObj(FDests);
    FreeObj(FCompare);
    inherited Destroy;
  end;


  { The folder may not exist on this side yet, then its name is not known to the group }
  function TItemsCopier.SideFolder(AGroup :TCmpFolder; AVer :Integer) :TString;
  begin
    Result := AGroup.GetFolder(AVer);
    if (Result = '') and (AGroup.ParentItem <> nil) then
      Result := AddFileName(SideFolder(AGroup.ParentItem.ParentGroup, AVer), RemoveBackSlash(AGroup.ParentItem.Name));
  end;


  procedure TItemsCopier.AddFile(const ASource, ADest :TString; AItem :TCmpFileItem);
  var
    vSrc, vDst :TWin32FindData;
  begin
    if StrEqual(ASource, ADest) then
      Exit;
    FSources.AddObject(ASource, AItem);
    FDests.Add(ADest);
    Inc(FFiles);
    if GetFileData(ADest, vDst) then begin
      Inc(FReplace);
      if GetFileData(ASource, vSrc) and (CompareFileTime(@vDst.ftLastWriteTime, @vSrc.ftLastWriteTime) > 0) then
        Inc(FNewer);
    end;
  end;


  procedure TItemsCopier.AddFolder(const ADest :TString);
  begin
    if WinFolderExists(LongName(ADest)) then
      Exit;
    FSources.AddObject('\', nil);
    FDests.Add(ADest);
    Inc(FFolders);
  end;


  { The folder was not scanned: there is no such folder on the other side, or the comparison is not recursive }
  procedure TItemsCopier.AddFromDisk(const ASource, ADest :TString);
  var
    vHandle :THandle;
    vData :TWin32FindData;
    vName :TString;
  begin
    CheckInterrupt;
    AddFolder(ADest);
    vHandle := FindFirstFile(PTChar(LongName(AddFileName(ASource, '*'))), vData);
    if vHandle = INVALID_HANDLE_VALUE then begin
      SetError(ASource, SysErrorMessage(GetLastError));
      Exit;
    end;
    try
      repeat
        vName := vData.cFileName;
        if (vName = '.') or (vName = '..') then
          Continue;
        if FILE_ATTRIBUTE_DIRECTORY and vData.dwFileAttributes = 0 then
          AddFile(AddFileName(ASource, vName), AddFileName(ADest, vName), nil)
        else
        if FILE_ATTRIBUTE_REPARSE_POINT and vData.dwFileAttributes <> 0 then
          Inc(FLinks)
        else
          AddFromDisk(AddFileName(ASource, vName), AddFileName(ADest, vName));
      until not FindNextFile(vHandle, vData);
    finally
      Windows.FindClose(vHandle);
    end;
  end;


  { AExplicit - selected by the user, else it is in a selected folder }
  procedure TItemsCopier.AddItem(AItem :TCmpFileItem; AExplicit :Boolean);
  var
    I, vFrom :Integer;
    vName, vSource, vDest :TString;
  begin
    vFrom := 1 - FTo;
    if faPresent and AItem.Attr[vFrom] = 0 then
      Exit;

    vName := RemoveBackSlash(AItem.Name);
    vSource := AddFileName(SideFolder(AItem.ParentGroup, vFrom), vName);
    vDest := AddFileName(SideFolder(AItem.ParentGroup, FTo), vName);

    if faDirectory and AItem.Attr[vFrom] <> 0 then begin
      if not AExplicit and (FILE_ATTRIBUTE_REPARSE_POINT and AItem.Attr[vFrom] <> 0) then
        Inc(FLinks)
      else
      if AItem.Subs <> nil then begin
        AddFolder(vDest);
        for I := 0 to AItem.Subs.Count - 1 do
          AddItem(AItem.Subs[I], False);
      end else
        AddFromDisk(vSource, vDest);
    end else
    if AExplicit or (AItem.GetResume <> crSame) then
      AddFile(vSource, vDest, AItem);
  end;


  function TItemsCopier.Prompt(AList :TStringList) :Boolean;
  var
    vLen :Integer;
    vTitle, vStr :TString;
    vItem :TCmpFileItem;
  begin
    Result := False;
    vTitle := GetMsgStr(strCopyLeftTitle);
    if FTo = 1 then
      vTitle := GetMsgStr(strCopyRightTitle);

    if FErrors > 0 then begin
      { Some folder cannot be read }
      ShowErrors;
      Exit;
    end;

    if FFiles + FFolders = 0 then begin
      ShowMessage(vTitle, GetMsgStr(strNothingToCopy), FMSG_MB_OK);
      Exit;
    end;

    vLen := FarGetWindowSize.CX - 20;
    vItem := AList.Objects[0] as TCmpFileItem;
    if AList.Count = 1 then
      vStr := ReduceFileName(AddFileName(SideFolder(vItem.ParentGroup, 1 - FTo), RemoveBackSlash(vItem.Name)), vLen) + #10;
    if (AList.Count > 1) or vItem.IsFolder then
      vStr := vStr + Format(GetMsgStr(strCopyFiles), [FFiles]) + #10;
    vStr := vStr + GetMsgStr(strCopyTo) + #10 + ReduceFileName(AddBackSlash(SideFolder(vItem.ParentGroup, FTo)), vLen);

    if FReplace > 0 then
      vStr := vStr + #10#1#10 + Format(GetMsgStr(strCopyReplace), [FReplace]);
    if FNewer > 0 then
      vStr := vStr + #10 + Format(GetMsgStr(strCopyNewer), [FNewer]);
    if FReplace > 0 then
      vStr := vStr + #10 + GetMsgStr(strBackupNames);
    if FLinks > 0 then
      vStr := vStr + #10#1#10 + Format(GetMsgStr(strCopyLinks), [FLinks]);

    Result := ShowMessageBut(vTitle, vStr, [GetMsgStr(strCopyBut), GetMsgStr(strCancel)], IntIf(FNewer > 0, FMSG_WARNING, 0)) = 0;
  end;


  procedure TItemsCopier.SetError(const AName, AMess :TString);
  begin
    if FErrors = 0 then
      FErrorStr := ReduceFileName(AName, FarGetWindowSize.CX - 20) + #10 + AMess;
    Inc(FErrors);
  end;


  procedure TItemsCopier.ShowErrors;
  begin
    if FErrors > 0 then
      ShowMessage(GetMsgStr(strError), Format(GetMsgStr(strErrCopy), [FErrors]) + #10 + FErrorStr, FMSG_WARNING or FMSG_MB_OK);
  end;


  procedure TItemsCopier.CopyOne(const ASource, ADest :TString);
  const
    cHidden = FILE_ATTRIBUTE_HIDDEN or FILE_ATTRIBUTE_SYSTEM;
  var
    vAttr, vError :DWORD;
    vExists :Boolean;
    vCopy :TString;
  begin
    if not MakeDirs(ExtractFilePath(ADest), vError) then begin
      SetError(ADest, SysErrorMessage(vError));
      Exit;
    end;

    vCopy := '';
    vAttr := GetFileAttributes(PTChar(LongName(ADest)));
    vExists := vAttr <> DWORD(-1);
    if vExists then begin
      if vAttr and (FILE_ATTRIBUTE_READONLY or FILE_ATTRIBUTE_DIRECTORY) <> 0 then begin
        SetError(ADest, GetMsgStr(strErrReadOnly));
        Exit;
      end;
      vCopy := BackupFile(ADest, vError);
      if vCopy = '' then begin
        SetError(ADest, GetMsgStr(strErrBackup) + #10 + SysErrorMessage(vError));
        Exit;
      end;
      if vAttr and cHidden <> 0 then
        { Windows does not replace such files }
        SetFileAttributes(PTChar(LongName(ADest)), vAttr and not cHidden);
    end;

    if CopyFile(PTChar(LongName(ASource)), PTChar(LongName(ADest)), not vExists) then
      Exit;

    vError := GetLastError;
    if vExists then begin
      CopyFile(PTChar(LongName(vCopy)), PTChar(LongName(ADest)), False);
      SetFileAttributes(PTChar(LongName(ADest)), vAttr);
    end;
    SetError(ADest, SysErrorMessage(vError));
  end;


  procedure TItemsCopier.Run;
  var
    I :Integer;
    vError :DWORD;
  begin
    FComp.InitProgress;
    try
      try
        for I := 0 to FDests.Count - 1 do begin
          CheckInterrupt;
          FComp.ShowProgress(StrLeftAjust(FDests[I], FComp.ProgressWidth), I * 100 div FDests.Count, GetMsgStr(strCopyProgress));
          if FSources[I] = '\' then begin
            if not MakeDirs(FDests[I], vError) then
              SetError(FDests[I], SysErrorMessage(vError));
          end else
            CopyOne(FSources[I], FDests[I]);
        end;
      except
        on E :ECtrlBreak do
          {Nothing: show what is done};
        else
          raise;
      end;
    finally
      FComp.DoneProgress;
    end;
  end;


 {-----------------------------------------------------------------------------}

  procedure UpdateFolderInfo(AItem :TCmpFileItem; AVer :Integer; const AName :TString);
  var
    vData :TWin32FindData;
  begin
    if GetFileData(AName, vData) and (FILE_ATTRIBUTE_DIRECTORY and vData.dwFileAttributes <> 0) then
      AItem.SetInfo(AVer, vData.dwFileAttributes, 0, FileTimeToDosFileDate(vData.ftLastWriteTime), 0);
  end;


  { Folders that were created for the copied files }
  procedure TItemsCopier.UpdateParents(AGroup :TCmpFolder);
  var
    vFolder :TString;
  begin
    if (AGroup.ParentItem = nil) or (AGroup.GetFolder(FTo) <> '') then
      Exit;
    UpdateParents(AGroup.ParentItem.ParentGroup);
    vFolder := SideFolder(AGroup, FTo);
    if WinFolderExists(LongName(vFolder)) then begin
      AGroup.SetFolder(FTo, vFolder);
      UpdateFolderInfo(AGroup.ParentItem, FTo, vFolder);
    end;
  end;


  procedure TItemsCopier.UpdateItem(AItem :TCmpFileItem);
  var
    I :Integer;
  begin
    UpdateParents(AItem.ParentGroup);
    if faDirectory and AItem.Attr[1 - FTo] <> 0 then begin
      UpdateFolderInfo(AItem, FTo, AddFileName(SideFolder(AItem.ParentGroup, FTo), RemoveBackSlash(AItem.Name)));
      if AItem.Subs <> nil then begin
        UpdateParents(AItem.Subs);
        for I := 0 to AItem.Subs.Count - 1 do
          UpdateItem(AItem.Subs[I]);
      end else
      if AItem.BothAttr(faPresent) and FComp.ScanItem(AItem) then
        FCompare.AddObject('', AItem);
    end else
    if not AItem.IsFolder then
      FComp.UpdateItemInfo(AItem);
  end;


  procedure TItemsCopier.UpdateItems(AList :TStringList);
  var
    I :Integer;
    vItem :TCmpFileItem;
  begin
    for I := 0 to AList.Count - 1 do
      UpdateItem(AList.Objects[I] as TCmpFileItem);

    for I := 0 to FSources.Count - 1 do
      if FSources.Objects[I] <> nil then begin
        vItem := FSources.Objects[I] as TCmpFileItem;
        { The time has a precision of 2 seconds, so the change may be not noticed }
        vItem.Content := ccNoCompare;
        FCompare.AddObject('', vItem);
      end;
    if FCompare.Count > 0 then
      FComp.CompareFilesContents('', FCompare);
  end;


 {-----------------------------------------------------------------------------}

  function CopyItems(AComp :TComparator; AList :TStringList; ATo :Integer) :Boolean;
  var
    I :Integer;
    vCopier :TItemsCopier;
  begin
    Result := False;
    vCopier := TItemsCopier.CreateEx(AComp, ATo);
    try
      try
        for I := 0 to AList.Count - 1 do
          vCopier.AddItem(AList.Objects[I] as TCmpFileItem, True);
      except
        on E :ECtrlBreak do
          Exit;
        else
          raise;
      end;

      if not vCopier.Prompt(AList) then
        Exit;

      Result := True;
      vCopier.Run;
      vCopier.UpdateItems(AList);
      vCopier.ShowErrors;

    finally
      FreeObj(vCopier);
    end;
  end;


end.
