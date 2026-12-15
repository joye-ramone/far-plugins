{$I Defines.inc}

unit VisCompArchive;

{******************************************************************************}
{* Visual Compare Far plugin                                                  *}
{* Reading files from a plugin panel: an archive, a disk image, a phone...    *}
{*                                                                            *}
{* Far has no function to get files from another plugin's panel, so this      *}
{* calls the functions of that plugin for the open panel, in the same way as  *}
{* Far itself does for View, Quick view and Find file (and LuaFAR, see        *}
{* far.Host.GetFiles). For subfolders the plugin goes to the folder and then  *}
{* back, so the panel does not change.                                        *}
{******************************************************************************}

interface

  uses
    Windows,
    MixTypes,
    MixUtils,
    MixStrings,
    MixClasses,
    MixWinUtils,

    Far_API,
    FarCtrl;


 {$ifdef Far3}
  type
    TGetFilesProc = function(var AInfo :TGetFilesInfo) :TIntPtr; stdcall;
    TGetFindDataProc = function(var AInfo :TGetFindDataInfo) :TIntPtr; stdcall;
    TFreeFindDataProc = procedure(const AInfo :TFreeFindDataInfo); stdcall;
    TSetDirectoryProc = function(const AInfo :TSetDirectoryInfo) :TIntPtr; stdcall;
 {$endif Far3}


  type
    { A folder of the panel, as the plugin shows it. The root is the folder open in the panel }
    TPanelFolder = class(TNamedObject)
    public
      constructor CreateEx(AParent :TPanelFolder; const AName :TString);
      destructor Destroy; override;

      procedure BeginScan;
      procedure AddItem(const AItem :TPluginPanelItem);
      procedure EndScan;

      { Path is relative to this folder. nil if there is no such folder }
      function FindFolder(const APath :TString) :TPanelFolder;

      { False if the folder cannot be extracted as a whole, with all its subfolders.
        AMaxSize - limit for one file, 0 - any size }
      function CanExtractWhole(AMaxSize :Int64; var ASize :Int64) :Boolean;

    private
      FParent  :TPanelFolder;
      FSubs    :TStringList;    { Subfolders, sorted by name }
      FNames   :TStringList;    { Only while scanning }
      FSize    :Int64;          { Of the files, without subfolders }
      FMaxFile :Int64;
      FScanned :Boolean;
      FComplex :Boolean;        { Links, equal names, names not allowed in Windows... }

    public
      property Complex :Boolean read FComplex write FComplex;
    end;


    TPanelItemProc = procedure(const AItem :TPluginPanelItem) of object;

    TPanelReader = class(TBasis)
    public
      destructor Destroy; override;

      { True if the plugin can show other folders, and the panel is a file (an archive, a disk image...) }
      function CanOpenFolders :Boolean;

      { Calls AProc for all items of the subfolder }
      function ReadFolder(AFolder :TPanelFolder; const AProc :TPanelItemProc) :Boolean;

      { Names of folders end with '\'. False if the plugin could not do it. Interrupted by the user - ECtrlBreak }
      function Extract(AFolder :TPanelFolder; ANames :TStringList; const ADestFolder :TString) :Boolean;

    private
      FRoot      :TPanelFolder;

     {$ifdef Far3}
      FPanel     :THandle;             { PANEL_ACTIVE or PANEL_PASSIVE }
      FRootPath  :TString;
      FHostFile  :TString;
      FGetFiles  :TGetFilesProc;
      FGetFindData  :TGetFindDataProc;
      FFreeFindData :TFreeFindDataProc;
      FSetDirectory :TSetDirectoryProc;

      function SetDir(APlugin :THandle; const ADir :TString) :Boolean;
      function GoToFolder(APlugin :THandle; AFolder :TPanelFolder; var ADepth :Integer) :Boolean;
      procedure GoBack(APlugin :THandle; ADepth :Integer);
      function GetItems(APlugin :THandle; var AData :TGetFindDataInfo) :Boolean;
      procedure FreeItems(const AData :TGetFindDataInfo);
      function ExtractItems(APlugin :THandle; ANames :TStringList; const AItems :array of PPluginPanelItem;
        ACount :Integer; const ADestFolder :TString) :Boolean;
     {$endif Far3}

    public
      property Root :TPanelFolder read FRoot;
    end;


  { nil if the plugin of the panel cannot extract files }
  function CreatePanelReader(APanel :THandle) :TPanelReader;

  function CreateTempFolder :TString;
  function CreateSubFolder(const AFolder, AName :TString) :TString;
  procedure DeleteTempFolder(const AFolder :TString);

  { Deletes extracted links: they would read files outside of the panel }
  procedure DeleteLinks(const AFolder :TString);

  { Name of an extracted file, AName = '' - the only file in the folder. '' if there is none }
  function GetExtractedFile(const AFolder :TString; const AName :TString = '') :TString;
  function GetExtractedSize(const AFileName :TString) :Int64;
  function TempFolderExists(const AFolder :TString) :Boolean;


{******************************************************************************}
{******************************} implementation {******************************}
{******************************************************************************}

  uses
    MixDebug;


  const
    FILE_ATTRIBUTE_REPARSE_POINT = $00000400;

    { Links are skipped: an extracted link would read some file outside of the panel }
    cNotFile = FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT;


  { False if the name of an extracted file or folder would be different, or a mask }
  function IsWinName(const AName :TString) :Boolean;
  var
    I :Integer;
  begin
    Result := False;
    if (AName = '') or (AName[Length(AName)] = '.') or (AName[Length(AName)] = ' ') then
      Exit;
    for I := 1 to Length(AName) do
      if (AName[I] < ' ') or (ChrPos(AName[I], '\/:*?"<>|') > 0) then
        Exit;
    Result := True;
  end;


  { For long paths }
  function ApiName(const AName :TString) :TString;
  begin
    Result := AName;
    if Copy(AName, 2, 2) = ':\' then
      Result := '\\?\' + AName;
  end;


  function CreatePanelReader(APanel :THandle) :TPanelReader;
 {$ifdef Far3}
  var
    vInfo :TPanelInfo;
    vPlugin :THandle;
    vPlugInfo :PFarGetPluginInformation;
    vModule :HMODULE;
    vProc :Pointer;
  begin
    Result := nil;

    if not FarGetPanelInfo(APanel, vInfo) or (PFLAGS_PLUGIN and vInfo.Flags = 0) then
      Exit;

    vPlugin := THandle(FarPluginControl(PCTL_FINDPLUGIN, PFM_GUID, @vInfo.OwnerGuid));
    if vPlugin = 0 then
      Exit;

    vModule := 0;
    vPlugInfo := nil;
    try
      if FarGetPluginInfo(vPlugin, vPlugInfo) then
        vModule := GetModuleHandle(vPlugInfo.ModuleName);
    finally
      MemFree(vPlugInfo);
    end;
    if vModule = 0 then
      Exit;

    vProc := GetProcAddress(vModule, 'GetFilesW');
    if vProc <> nil then begin
      Result := TPanelReader.Create;
      Result.FRoot := TPanelFolder.CreateEx(nil, '');
      Result.FPanel := APanel;
      Result.FRootPath := FarPanelGetCurrentDirectory(APanel);
      Result.FHostFile := FarPanelString(APanel, FCTL_GETPANELHOSTFILE);
      Pointer(@Result.FGetFiles) := vProc;
      Pointer(@Result.FGetFindData) := GetProcAddress(vModule, 'GetFindDataW');
      Pointer(@Result.FFreeFindData) := GetProcAddress(vModule, 'FreeFindDataW');
      Pointer(@Result.FSetDirectory) := GetProcAddress(vModule, 'SetDirectoryW');
    end;
 {$else}
  begin
    Result := nil;
 {$endif Far3}
  end;


 {-----------------------------------------------------------------------------}
 { TPanelFolder                                                                }
 {-----------------------------------------------------------------------------}

  constructor TPanelFolder.CreateEx(AParent :TPanelFolder; const AName :TString);
  begin
    CreateName(AName);
    FParent := AParent;
    FSubs := TStringList.Create;
    FSubs.Sorted := True;
  end;


  destructor TPanelFolder.Destroy; {override;}
  var
    I :Integer;
  begin
    for I := 0 to FSubs.Count - 1 do
      FSubs.Objects[I].Free;
    FreeObj(FSubs);
    FreeObj(FNames);
    inherited Destroy;
  end;


  procedure TPanelFolder.BeginScan;
  begin
    FreeObj(FNames);
    FNames := TStringList.Create;
    FNames.Sorted := True;
  end;


  procedure TPanelFolder.AddItem(const AItem :TPluginPanelItem);
 {$ifdef Far3}
  var
    vName :TString;
    vIndex :Integer;
    vFolder :TPanelFolder;
  begin
    vName := AItem.FileName;

    if not IsWinName(vName) or (AItem.FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT <> 0) or (FNames.IndexOf(vName) <> -1) then
      FComplex := True
    else
      FNames.Add(vName);

    if AItem.FileAttributes and FILE_ATTRIBUTE_DIRECTORY <> 0 then begin
      vFolder := TPanelFolder.CreateEx(Self, vName);
      vIndex := FSubs.IndexOf(vName);
      if vIndex = -1 then
        FSubs.AddObject(vName, vFolder)
      else begin
        { Differs only in case. The last one counts, like in TComparator.AddItem }
        FSubs.Objects[vIndex].Free;
        FSubs.Objects[vIndex] := vFolder;
      end;
    end else
    begin
      Inc(FSize, AItem.FileSize);
      if Int64(AItem.FileSize) > FMaxFile then
        FMaxFile := AItem.FileSize;
    end;
 {$else}
  begin
 {$endif Far3}
  end;


  procedure TPanelFolder.EndScan;
  begin
    FreeObj(FNames);
    FScanned := True;
  end;


  function TPanelFolder.FindFolder(const APath :TString) :TPanelFolder;
  var
    I, vPos, vIndex :Integer;
  begin
    Result := Self;
    I := 1;
    while (Result <> nil) and (I <= Length(APath)) do begin
      vPos := I;
      while (vPos <= Length(APath)) and (APath[vPos] <> '\') do
        Inc(vPos);
      vIndex := Result.FSubs.IndexOf(Copy(APath, I, vPos - I));
      if vIndex = -1 then
        Result := nil
      else
        Result := Result.FSubs.Objects[vIndex] as TPanelFolder;
      I := vPos + 1;
    end;
  end;


  function TPanelFolder.CanExtractWhole(AMaxSize :Int64; var ASize :Int64) :Boolean;
  var
    I :Integer;
  begin
    Result := False;
    if not FScanned or FComplex or ((AMaxSize > 0) and (FMaxFile > AMaxSize)) then
      Exit;
    Inc(ASize, FSize);
    for I := 0 to FSubs.Count - 1 do
      if not (FSubs.Objects[I] as TPanelFolder).CanExtractWhole(AMaxSize, ASize) then
        Exit;
    Result := True;
  end;


 {-----------------------------------------------------------------------------}
 { TPanelReader                                                                }
 {-----------------------------------------------------------------------------}

  destructor TPanelReader.Destroy; {override;}
  begin
    FreeObj(FRoot);
    inherited Destroy;
  end;


  function TPanelReader.CanOpenFolders :Boolean;
  begin
   {$ifdef Far3}
    Result := (FHostFile <> '') and Assigned(FGetFindData) and Assigned(FFreeFindData) and Assigned(FSetDirectory);
   {$else}
    Result := False;
   {$endif Far3}
  end;


 {$ifdef Far3}
  function TPanelReader.SetDir(APlugin :THandle; const ADir :TString) :Boolean;
  var
    vInfo :TSetDirectoryInfo;
  begin
    FillZero(vInfo, SizeOf(vInfo));
    vInfo.StructSize := SizeOf(vInfo);
    vInfo.hPanel := APlugin;
    vInfo.Dir := PFarChar(ADir);
    vInfo.OpMode := OPM_SILENT or OPM_FIND;
    Result := FSetDirectory(vInfo) <> 0;
  end;


  { One by one, with the names exactly as the plugin gave them }
  function TPanelReader.GoToFolder(APlugin :THandle; AFolder :TPanelFolder; var ADepth :Integer) :Boolean;
  begin
    Result := True;
    if AFolder.FParent <> nil then begin
      Result := GoToFolder(APlugin, AFolder.FParent, ADepth) and SetDir(APlugin, AFolder.Name);
      if Result then
        Inc(ADepth);
    end;
  end;


  procedure TPanelReader.GoBack(APlugin :THandle; ADepth :Integer);
  begin
    while (ADepth > 0) and SetDir(APlugin, '..') do
      Dec(ADepth);

    { Far keeps pointers to strings of the plugin (the current folder...), they may be not valid now.
      This call makes Far get them again }
    if StrEqual(FarPanelGetCurrentDirectory(FPanel), FRootPath) then
      Exit;

    SetDir(APlugin, '\');
    if FRootPath <> '' then
      SetDir(APlugin, FRootPath);
    if not StrEqual(FarPanelGetCurrentDirectory(FPanel), FRootPath) then
      { Could not go back: let Far show the folder where the plugin is }
      FARAPI.Control(FPanel, FCTL_UPDATEPANEL, 0, nil);
  end;


  function TPanelReader.GetItems(APlugin :THandle; var AData :TGetFindDataInfo) :Boolean;
  begin
    FillZero(AData, SizeOf(AData));
    AData.StructSize := SizeOf(AData);
    AData.hPanel := APlugin;
    AData.OpMode := OPM_SILENT or OPM_FIND;
    Result := FGetFindData(AData) <> 0;
  end;


  procedure TPanelReader.FreeItems(const AData :TGetFindDataInfo);
  var
    vFree :TFreeFindDataInfo;
  begin
    FillZero(vFree, SizeOf(vFree));
    vFree.StructSize := SizeOf(vFree);
    vFree.hPanel := AData.hPanel;
    vFree.PanelItem := AData.PanelItem;
    vFree.ItemsNumber := AData.ItemsNumber;
    FFreeFindData(vFree);
  end;
 {$endif Far3}


  function TPanelReader.ReadFolder(AFolder :TPanelFolder; const AProc :TPanelItemProc) :Boolean;
 {$ifdef Far3}
  var
    I, vDepth :Integer;
    vPanel :TPanelInfo;
    vData :TGetFindDataInfo;
  begin
    Result := False;
    if not CanOpenFolders or not FarGetPanelInfo(FPanel, vPanel) or (vPanel.PluginHandle = 0) then
      Exit;

    vDepth := 0;
    try
      if GoToFolder(vPanel.PluginHandle, AFolder, vDepth) and GetItems(vPanel.PluginHandle, vData) then
        try
          for I := 0 to Integer(vData.ItemsNumber) - 1 do
            AProc(vData.PanelItem[I]);
          Result := True;
        finally
          FreeItems(vData);
        end;
    finally
      GoBack(vPanel.PluginHandle, vDepth);
    end;
 {$else}
  begin
    Result := False;
 {$endif Far3}
  end;


 {$ifdef Far3}
  { All files in one call: one by one, a solid archive would be unpacked again for every file }
  function TPanelReader.ExtractItems(APlugin :THandle; ANames :TStringList; const AItems :array of PPluginPanelItem;
    ACount :Integer; const ADestFolder :TString) :Boolean;
  var
    I, vIndex, vCount, vRes :Integer;
    vName :TString;
    vNames :TStringList;
    vFound :array of PPluginPanelItem;
    vItems :array of TPluginPanelItem;
    vInfo :TGetFilesInfo;
  begin
    Result := False;
    vNames := TStringList.Create;
    try
      vNames.Sorted := True;
      vNames.Duplicates := dupIgnore;
      for I := 0 to ANames.Count - 1 do
        vNames.Add(ANames[I]);
      SetLength(vFound, vNames.Count);
      for I := 0 to vNames.Count - 1 do
        vFound[I] := nil;

      { Of several items with the same name the last one counts, like in TComparator.AddItem }
      for I := 0 to ACount - 1 do
        if AItems[I] <> nil then begin
          vName := AItems[I].FileName;
          if AItems[I].FileAttributes and FILE_ATTRIBUTE_DIRECTORY <> 0 then
            vName := vName + '\';
          vIndex := vNames.IndexOf(vName);
          if vIndex <> -1 then
            vFound[vIndex] := AItems[I];
        end;

      vCount := 0;
      SetLength(vItems, vNames.Count);
      for I := 0 to vNames.Count - 1 do
        if (vFound[I] <> nil) and (vFound[I].FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT = 0) then begin
          vItems[vCount] := vFound[I]^;
          Inc(vCount);
        end;
      if vCount = 0 then
        Exit;

      FillZero(vInfo, SizeOf(vInfo));
      vInfo.StructSize := SizeOf(vInfo);
      vInfo.hPanel := APlugin;
      vInfo.PanelItem := @vItems[0];
      vInfo.ItemsNumber := vCount;
      vInfo.DestPath := PFarChar(ADestFolder);
      vInfo.OpMode := OPM_SILENT or OPM_FIND;

      vRes := FGetFiles(vInfo);
      if vRes = -1 then
        CtrlBreakException;
      Result := vRes <> 0;

    finally
      FreeObj(vNames);
    end;
  end;
 {$endif Far3}


  function TPanelReader.Extract(AFolder :TPanelFolder; ANames :TStringList; const ADestFolder :TString) :Boolean;
 {$ifdef Far3}
  var
    I, vCount, vDepth :Integer;
    vPanel :TPanelInfo;
    vItems :array of PPluginPanelItem;
    vData :TGetFindDataInfo;
  begin
    Result := False;
    if (AFolder = nil) or (ANames.Count = 0) or not FarGetPanelInfo(FPanel, vPanel) or (vPanel.PluginHandle = 0) then
      Exit;

    if AFolder = FRoot then begin
      vCount := vPanel.ItemsNumber;
      SetLength(vItems, vCount + 1);
      for I := 0 to vCount do
        vItems[I] := nil;
      try
        for I := 0 to vCount - 1 do
          vItems[I] := FarPanelItem(FPanel, FCTL_GETPANELITEM, I);
        Result := ExtractItems(vPanel.PluginHandle, ANames, vItems, vCount, ADestFolder);
      finally
        for I := 0 to vCount - 1 do
          MemFree(vItems[I]);
      end;
      Exit;
    end;

    if not CanOpenFolders then
      Exit;

    vDepth := 0;
    try
      if GoToFolder(vPanel.PluginHandle, AFolder, vDepth) and GetItems(vPanel.PluginHandle, vData) then
        try
          vCount := vData.ItemsNumber;
          SetLength(vItems, vCount + 1);
          for I := 0 to vCount - 1 do
            vItems[I] := @vData.PanelItem[I];
          Result := ExtractItems(vPanel.PluginHandle, ANames, vItems, vCount, ADestFolder);
        finally
          FreeItems(vData);
        end;
    finally
      GoBack(vPanel.PluginHandle, vDepth);
    end;
 {$else}
  begin
    Result := False;
 {$endif Far3}
  end;


 {-----------------------------------------------------------------------------}

  var
    vTempCount :Integer;


  function CreateTempFolder :TString;
  begin
    repeat
      Inc(vTempCount);
      Result := AddFileName(StrGetTempPath, 'VisComp-' + Int2Str(GetCurrentProcessId) + '-' + Int2Str(vTempCount));
      if CreateDirectory(PTChar(Result), nil) then
        Exit;
    until GetLastError <> ERROR_ALREADY_EXISTS;
    Result := '';
  end;


  function CreateSubFolder(const AFolder, AName :TString) :TString;
  begin
    Result := AddFileName(AFolder, AName);
    if not CreateDirectory(PTChar(ApiName(Result)), nil) then
      Result := '';
  end;


  function TempFolderExists(const AFolder :TString) :Boolean;
  var
    vAttr :DWORD;
  begin
    vAttr := GetFileAttributes(PTChar(ApiName(AFolder)));
    Result := (vAttr <> DWORD(-1)) and (vAttr and cNotFile = FILE_ATTRIBUTE_DIRECTORY);
  end;


  { Never goes into links, only deletes them }
  procedure CleanFolder(const AFolder :TString; AOnlyLinks :Boolean);
  var
    vHandle :THandle;
    vSRec :TWin32FindData;
    vFileName, vName :TString;
    vIsFolder :Boolean;
  begin
    vHandle := FindFirstFile(PTChar(ApiName(AddFileName(AFolder, '*'))), vSRec);
    if vHandle = INVALID_HANDLE_VALUE then
      Exit;
    repeat
      vName := vSRec.cFileName;
      if (vName = '.') or (vName = '..') then
        Continue;

      vFileName := AddFileName(AFolder, vName);
      vIsFolder := vSRec.dwFileAttributes and cNotFile = FILE_ATTRIBUTE_DIRECTORY;
      if vIsFolder then
        CleanFolder(vFileName, AOnlyLinks);
      if AOnlyLinks and (vSRec.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT = 0) then
        Continue;

      vFileName := ApiName(vFileName);
      if vSRec.dwFileAttributes and (FILE_ATTRIBUTE_READONLY or FILE_ATTRIBUTE_REPARSE_POINT) = FILE_ATTRIBUTE_READONLY then
        SetFileAttributes(PTChar(vFileName), FILE_ATTRIBUTE_NORMAL);
      if vSRec.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY <> 0 then
        RemoveDirectory(PTChar(vFileName))
      else
        Windows.DeleteFile(PTChar(vFileName));
    until not FindNextFile(vHandle, vSRec);
    FindClose(vHandle);
  end;


  procedure DeleteTempFolder(const AFolder :TString);
  begin
    if AFolder = '' then
      Exit;
    CleanFolder(AFolder, False);
    RemoveDirectory(PTChar(ApiName(AFolder)));
  end;


  procedure DeleteLinks(const AFolder :TString);
  begin
    CleanFolder(AFolder, True);
  end;


  function GetExtractedFile(const AFolder :TString; const AName :TString = '') :TString;
  var
    vHandle :THandle;
    vSRec :TWin32FindData;
    vMask :TString;
  begin
    Result := '';
    if (AFolder = '') or ((AName <> '') and not IsWinName(AName)) then
      Exit;
    vMask := AName;
    if vMask = '' then
      vMask := '*';
    vHandle := FindFirstFile(PTChar(ApiName(AddFileName(AFolder, vMask))), vSRec);
    if vHandle = INVALID_HANDLE_VALUE then
      Exit;
    repeat
      if vSRec.dwFileAttributes and cNotFile = 0 then begin
        Result := AddFileName(AFolder, vSRec.cFileName);
        if AName <> '' then
          Result := ApiName(Result);
        Break;
      end;
    until not FindNextFile(vHandle, vSRec);
    FindClose(vHandle);
  end;


  function GetExtractedSize(const AFileName :TString) :Int64;
  var
    vHandle :THandle;
    vSRec :TWin32FindData;
  begin
    Result := -1;
    vHandle := FindFirstFile(PTChar(AFileName), vSRec);
    if vHandle <> INVALID_HANDLE_VALUE then begin
      FindClose(vHandle);
      Result := MakeInt64(vSRec.nFileSizeLow, vSRec.nFileSizeHigh);
    end;
  end;


end.
