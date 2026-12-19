{******************************************************************************}
{* (c) 2010 Max Rusov                                                         *}
{*                                                                            *}
{* Visual Compare Far plugin                                                  *}
{******************************************************************************}

{$I Defines.inc}

{-$Define bUseCRC}

unit VisCompFiles;

interface

  uses
    Windows,
    MixTypes,
    MixUtils,
    MixStrings,
    MixFormat,
    MixClasses,
    MixWinUtils,
    MixCRC,

    Far_API,
    FarCtrl,
    FarMatch,
    VisCompCtrl,
    VisCompArchive,
    VisCompTexts;


  const
    faPresent  = $1000;
    faError    = $2000;

    faComparedAttrs = faReadOnly or faHidden or faSysFile or faArchive;


  type
    TCompareContent = (
      ccNoCompare,
      ccSame,
      ccDiff
    );


    TCompareResume = (
      crSame,
      crDiff,
      crUncomp,
      crOrphan
    );

    TFolderResume = set of TCompareResume;


  type
    TCmpFileItem = class;
    TComparator = class;

    TCmpFolder = class(TObjList)
    public
      ParentItem   :TCmpFileItem;

      Folder1      :TString;
      Folder2      :TString;

      SameCount    :Integer;
      DiffCount    :Integer;
      UncompCount  :Integer;
      OrphanCount  :array[0..1] of Integer;

    public
      procedure CleanupDeletedItems;
      function GetFolder(AVer :Integer) :TString;
      procedure SetFolder(AVer :Integer; const AFolder :TString);
    end;


    TCmpFileItem = class(TNamedObject)
    public
      ParentGroup :TCmpFolder;

      Subs    :TCmpFolder;
      Size    :Array[0..1] of Int64;
      Time    :Array[0..1] of Integer;
      Attr    :Array[0..1] of Word;
      CRCs    :Array[0..1] of TCRC;

      Content :TCompareContent;
      NeedRead :Boolean;       { To be extracted and compared, see CompareArchives }

    public
      destructor Destroy; override;
      procedure SetInfo(AVer :Integer; AAttr :Word; ASize :Int64; ATime :Integer; aCRC :TCRC);

      function HasAttr(A :Word) :boolean;
      function BothAttr(A :Word) :boolean;
      function IsFolder :Boolean;
      function IsDifferent :Boolean;

      function GetResume :TCompareResume;
      function GetFolderResume :TFolderResume;
      function GetFullFileName(AVer :Integer) :TString;
    end;


    TFilterMask = class(TBasis)
    public
      constructor CreateFileMask(const AMask :TString);
      destructor Destroy; override;
      function Check(const AStr :TString; var APos, ALen :Integer) :Boolean;

    private
      FSubMasks :TObjList;
      FMask     :TString;
      FExact    :Boolean;
      FRegExp   :Boolean;
      FNot      :Boolean;
    end;


    TDataProvider = class(TBasis)
    public
      constructor CreateEx(const AFolder :TString);
      procedure Enumerate(const AFolder :TString); virtual; abstract;
      function GetInfo(const AFolder, AFileName :TString; var Attr :Word; var ASize :Int64; var ATime :Integer) :boolean; virtual;

      function MakePath(const AFolder :TString) :TString; virtual;
      function GetRealFileName(const AFolder, AFileName :TString) :TString; virtual;
      function GetViewFileName(const AFolder, AFileName :TString) :TString; virtual;
      function GetPanelTitle(const AFolder :TString) :TString; virtual;

      function CanRecurse :Boolean; virtual;
      function CanGetFile :Boolean; virtual;
      function CanGetCRC :Boolean; virtual;
      function CanReadFile :Boolean; virtual;

      { An ordinary folder: files can be copied to it }
      function CanWriteFile :Boolean; virtual;

      { An archive or another plugin panel: files must be extracted to be read }
      function IsArchive :Boolean; virtual;
      { Adds files and folders (with '\' at the end) of AFolder to the extracted ones }
      procedure PrepareFiles(const AFolder :TString; ANames :TStringList); virtual;
      procedure ReleaseFiles; virtual;
      { True if files of AFolder were not extracted with its parent folder, and it must be done separately }
      function NeedRetry(const AFolder :TString) :Boolean; virtual;
      { True if the folder can be extracted with one call. Adds its size }
      function CanExtractWhole(const AFolder :TString; var ASize :Int64) :Boolean; virtual;

    protected
      FFolder     :TString;
      FComparator :TComparator;
    end;

    TFileProvider = class(TDataProvider)
    public
      procedure Enumerate(const AFolder :TString); override;
      function CanWriteFile :Boolean; override;
    end;

    TSVNProvider = class(TDataProvider)
    public
      constructor CreateEx(const AFolder :TString);
      procedure Enumerate(const AFolder :TString); override;

      function GetRealFileName(const AFolder, AFileName :TString) :TString; override;
      function GetViewFileName(const AFolder, AFileName :TString) :TString; override;
    end;

    TPluginProvider = class(TDataProvider)
    public
      constructor CreateEx(const AFolder :TString; ASide :Integer);
      destructor Destroy; override;
      procedure Enumerate(const AFolder :TString); override;

      function CanRecurse :Boolean; override;
      function CanGetFile :Boolean; override;
      function CanReadFile :Boolean; override;
      function GetPanelTitle(const AFolder :TString) :TString; override;
      function GetRealFileName(const AFolder, AFileName :TString) :TString; override;

      function IsArchive :Boolean; override;
      procedure PrepareFiles(const AFolder :TString; ANames :TStringList); override;
      procedure ReleaseFiles; override;
      function NeedRetry(const AFolder :TString) :Boolean; override;
      function CanExtractWhole(const AFolder :TString; var ASize :Int64) :Boolean; override;

    private
      FSide     :Integer;
      FActive   :Boolean;
      FRealFile :Boolean;
      FTitle    :TString;

      FReader   :TPanelReader;
      FWarned   :Boolean;
      FScan     :TPanelFolder;  { Folder that is being enumerated }
      FBatchDir :TString;       { Files of the current PrepareFiles... }
      FBatchFolders :TStringList; { ...'\' + folder of the panel -> number of the subfolder in FBatchDir }
      FKeepNames :TStringList;  { Files opened by the user... }
      FKeepDirs :TStringList;   { ...and their temp folders }

      procedure AddPanelItem(const AItem :TPluginPanelItem);
      function GetBatchFolder(const AFolder :TString) :TString;
      function ExtractFiles(const AFolder :TString; ANames :TStringList; const ADestFolder :TString) :Boolean;
    end;


    TComparator = class(TBasis)
    public
      constructor CreateEx(ASource1, ASource2 :TDataProvider);
      destructor Destroy; override;

      procedure CompareFolders; virtual;
      procedure CompareFolderContents(AFolder :TCmpFolder);

      function NeedCompareFiles(AItem :TCmpFileItem) :Boolean;
      function CanReadItem(AItem :TCmpFileItem) :Boolean;
      procedure CompareFilesContents(const ABaseFolder :TString; AList :TStringList);
      procedure CompareArchives(AList :TStringList);

      function CompareContents(const AFileName1, AFileName2 :TString; AItem :TCmpFileItem) :Boolean;
      function CompareContentsText(const AFileName1, AFileName2 :TString) :Boolean;
      function CompareContentsBin(const AFileName1, AFileName2 :TString) :Boolean;
      function CompareContentsCRC(const AFileName1, AFileName2 :TString) :Boolean;

      function UpdateItemInfo(AItem :TCmpFileItem) :Boolean;

      function RealFileName(AItem :TCmpFileItem; AVer :Integer) :TString;
      function ViewFileName(AItem :TCmpFileItem; AVer :Integer) :TString; overload;
      function ViewFileName(const AFolder, AName :TString; AVer :Integer) :TString; overload;
      function PanelTitle(const AFolder :TString; AVer :Integer) :TString;

      function CanCompareCRC :Boolean;
      function CanCompareContents :Boolean;
      function CanGetFile(ASide :Integer) :Boolean;
      function CanReadFile(ASide :Integer) :Boolean;
      function HasArchive :Boolean;
      { Both sides are ordinary folders. False if there is an archive on any side, even if the other one is a folder }
      function CanCopyFiles :Boolean;

      { Reads the contents of a folder that was not scanned before. False if it is not needed }
      function ScanItem(AItem :TCmpFileItem) :Boolean;

      procedure InitProgress;
      procedure DoneProgress;
      procedure ShowProgress(const AMess :TString; APerc :Integer; const ATitle :TString = '');

      procedure AddItem(const AName :TString; Attr :Word; ASize :Int64; ATime :Integer; ACRC :TCRC = 0);

    private
      FSources   :array[0..1] of TDataProvider;

      FResults   :TCmpFolder;
      FInclMasks :TFilterMask;
      FExclMasks :TFilterMask;

      FSave      :THandle;
      FWidth     :Integer;

      FStart     :Cardinal;
      FLast      :Cardinal;

      FFolders   :Integer;
      FFiles     :Integer;
      FTotFiles  :Integer;
      FSize      :TInt64;
      FTotSize   :TInt64;

      FCurList   :TCmpFolder;
      FCurVer    :Integer;
      FCurFile   :TString;

      procedure InitMasks;
      procedure UpdateProgress1(const AFolder :TString);
      procedure ScanFolders(AList :TCmpFolder; const AFolder1, AFolder2 :TString);
      procedure UpdateProgress2(AddSize :Int64);
      procedure CompareItem(AItem :TCmpFileItem);

    public
      property Results :TCmpFolder read FResults;
      property ProgressWidth :Integer read FWidth;
    end;


  { Asks and raises ECtrlBreak if Esc was pressed }
  procedure CheckInterrupt;

  procedure UpdateFolderDidgets(AList :TCmpFolder);

{******************************************************************************}
{******************************} implementation {******************************}
{******************************************************************************}

  uses
    MixDebug;


  const
    cTmpBufSize = 1 * 1024 * 1024;
    cMaxTextSize = 512 * 1024 * 1024;  { Larger files are not loaded as text, even without a limit in the options }
    cBatchSize  = 256 * 1024 * 1024;  { How much to extract from archives to the temp folder at once }
    cExtraSize  = 16 * 1024 * 1024;   { How much not needed may be extracted with a folder }

  var
    vTmpBuf1 :Pointer;
    vTmpBuf2 :Pointer;



  procedure CheckInterrupt;
  begin
    if CheckForEsc then
      if ShowMessage(GetMsgStr(strInterrupt), GetMsgStr(strInterruptPrompt) + #10#10 + GetMsgStr(strYes) + #10 + GetMsgStr(strNo), FMSG_WARNING, 2) = 0 then
        CtrlBreakException
  end;


  function SafeCheck(var ALast :Cardinal) :Boolean;
  var
    vTick :Cardinal;
  begin
    Result := False;
    vTick := GetTickCount;
    if TickCountDiff(vTick, ALast) < 10 then
      Exit;
    ALast := vTick;
    CheckInterrupt;
    Result := True;
  end;


  function MulDiv64(A, B, C :Int64) :Int64;
  begin
    Result := 0;
    if C > 0 then
      Result := (A * B) div C;
  end;


 {-----------------------------------------------------------------------------}
 { TFilterMask                                                                 }
 {-----------------------------------------------------------------------------}

  constructor TFilterMask.CreateFileMask(const AMask :TString);
  var
    vPos :Integer;
    vStr :TString;
  begin
    Create;
    FExact := True;
    FRegExp := True;

    vPos := ChrsPos([',', ';'], AMask);
    if vPos = 0 then
      FMask := AMask
    else begin
      FSubMasks := TObjList.Create;
      vStr := AMask;
      repeat
        FSubMasks.Add( TFilterMask.CreateFileMask(Copy(vStr, 1, vPos - 1)) );
        vStr := Copy(vStr, vPos + 1, MaxInt);
        vPos := ChrsPos([',', ';'], vStr);
      until vPos = 0;
      if vStr <> '' then
        FSubMasks.Add( TFilterMask.CreateFileMask(vStr) );
    end;
  end;


  destructor TFilterMask.Destroy; {override;}
  begin
    FreeObj(FSubMasks);
    inherited Destroy;
  end;


  function TFilterMask.Check(const AStr :TString; var APos, ALen :Integer) :Boolean;
  var
    I :Integer;
  begin
    if FSubMasks = nil then begin
      if FExact then
        Result := StringMatch(FMask, '', PTChar(AStr), APos, ALen)
      else
        Result := CheckMask(FMask, AStr, FREgExp, APos, ALen);
      if FNot then
        Result := not Result;
    end else
    begin
      Result := False;
      for I := 0 to FSubMasks.Count - 1 do
        if TFilterMask(FSubMasks[I]).Check(AStr, APos, ALen) then begin
          Result := True;
          Exit;
        end;
    end;
  end;


 {-----------------------------------------------------------------------------}
 {                                                                             }
 {-----------------------------------------------------------------------------}

  procedure TCmpFolder.CleanupDeletedItems;
  var
    I :Integer;
    vItem :TCmpFileItem;
  begin
    for I := Count - 1 downto 0 do begin
      vItem := Items[I];
      if not vItem.HasAttr(faPresent) then
        Delete(I)
      else begin
        if vItem.IsFolder and (vItem.Subs <> nil) then
          vItem.Subs.CleanupDeletedItems;
      end;
    end;
  end;


  function TCmpFolder.GetFolder(AVer :Integer) :TString;
  begin
    if AVer = 0 then
      Result := Folder1
    else
      Result := Folder2;
  end;


  procedure TCmpFolder.SetFolder(AVer :Integer; const AFolder :TString);
  begin
    if AVer = 0 then
      Folder1 := AFolder
    else
      Folder2 := AFolder;
  end;


 {-----------------------------------------------------------------------------}
 {                                                                             }
 {-----------------------------------------------------------------------------}

  destructor TCmpFileItem.Destroy; {override;}
  begin
    FreeObj(Subs);
    inherited Destroy;
  end;


  procedure TCmpFileItem.SetInfo(AVer :Integer; AAttr :Word; ASize :Int64; ATime :Integer; aCRC :TCRC);
  begin
    Attr[AVer] := AAttr or faPresent;
    Size[AVer] := ASize;
    Time[AVer] := ATime;
    CRCs[AVer] := aCRC;
  end;


  function TCmpFileItem.HasAttr(A :Word) :boolean;
  begin
    Result := (A and Attr[0] = A) or (A and Attr[1] = A);
  end;


  function TCmpFileItem.BothAttr(A :Word) :boolean;
  begin
    Result := (A and Attr[0] = A) and (A and Attr[1] = A);
  end;


  function TCmpFileItem.IsFolder :Boolean;
  begin
    Result := HasAttr(faDirectory);
  end;


  function TCmpFileItem.IsDifferent :Boolean;
  begin
    Result :=
      (optCompareTime and (Time[0] <> Time[1])) or
      (optCompareSize and (Size[0] <> Size[1])) or
      (optCompareAttr and (Attr[0] and faComparedAttrs <> Attr[1] and faComparedAttrs)) or
      (optCompareContents and not HasAttr(faDirectory) and (Content = ccDiff));
  end;


  function TCmpFileItem.GetResume :TCompareResume;
  begin
    if BothAttr(faPresent) then begin
      Result := crSame;

      if BothAttr(faDirectory) then begin
        if optCompareFolderAttrs and IsDifferent then
          Result := crDiff
      end else
      begin
        if IsDifferent then
          Result := crDiff
        else
        if optCompareContents and (Content = ccNoCompare) then
          Result := crUncomp;
      end;

    end else
      Result := crOrphan;
  end;


  function TCmpFileItem.GetFolderResume :TFolderResume;
  begin
    Result := [];
    if Subs <> nil then
      with Subs do begin
        if SameCount > 0 then
          Result := Result + [crSame];
        if DiffCount > 0 then
          Result := Result + [crDiff];
        if UncompCount > 0 then
          Result := Result + [crUncomp];
        if OrphanCount[0] > 0 then
          Result := Result + [crOrphan];
        if OrphanCount[1] > 0 then
          Result := Result + [crOrphan];
      end;
  end;

(*
  function TCmpFileItem.GetResume :TCompareResume;
  begin
    if BothAttr(faPresent) then begin
      Result := crSame;

      if BothAttr(faDirectory) then begin

        if Subs <> nil then
          with Subs do begin
            if (DiffCount[0] > 0) or (DiffCount[1] > 0) or (OrphanCount[0] > 0) or (OrphanCount[1] > 0) then
              if (SameCount[0] > 0) or (SameCount[1] > 0) then
                Result := crMixed {Contents}
              else
                Result := crDiff {Contents}
          end;

        if Result <> crMixed then
          if optCompareFolderAttrs and (GetCompFlags <> []) then
            Result := crDiff

      end else
      begin
        if GetCompFlags <> [] then
          Result := crDiff;
      end;

    end else
      Result := crOrphan;
  end;
*)


  function TCmpFileItem.GetFullFileName(AVer :Integer) :TString;
  begin
    Result := AddFileName(ParentGroup.GetFolder(AVer), FName);
  end;


 {-----------------------------------------------------------------------------}
 { TDataProvider                                                               }
 {-----------------------------------------------------------------------------}

  constructor TDataProvider.CreateEx(const AFolder :TString);
  begin
    Create;
    FFolder := AFolder;
  end;


  function TDataProvider.CanRecurse :Boolean; {virtual;}
  begin
    Result := True;
  end;


  function TDataProvider.CanGetFile :Boolean; {virtual;}
  begin
    Result := True;
  end;


  function TDataProvider.CanGetCRC :Boolean; {virtual;}
  begin
    Result := False;
  end;


  function TDataProvider.CanReadFile :Boolean; {virtual;}
  begin
    Result := CanGetFile;
  end;


  function TDataProvider.CanWriteFile :Boolean; {virtual;}
  begin
    Result := False;
  end;


  function TDataProvider.IsArchive :Boolean; {virtual;}
  begin
    Result := False;
  end;


  procedure TDataProvider.PrepareFiles(const AFolder :TString; ANames :TStringList); {virtual;}
  begin
  end;


  function TDataProvider.NeedRetry(const AFolder :TString) :Boolean; {virtual;}
  begin
    Result := False;
  end;


  function TDataProvider.CanExtractWhole(const AFolder :TString; var ASize :Int64) :Boolean; {virtual;}
  begin
    Result := True;
  end;


  procedure TDataProvider.ReleaseFiles; {virtual;}
  begin
  end;


  function TDataProvider.MakePath(const AFolder :TString) :TString; {virtual;}
  begin
    Result := AddFileName(FFolder, AFolder)
  end;


  function TDataProvider.GetRealFileName(const AFolder, AFileName :TString) :TString; {virtual;}
  begin
    Result := AddFileName(AFolder, AFileName);
  end;


  function TDataProvider.GetViewFileName(const AFolder, AFileName :TString) :TString; {virtual;}
  begin
    Result := AddFileName(AFolder, AFileName);
  end;


  function TDataProvider.GetPanelTitle(const AFolder :TString) :TString; {virtual;}
  begin
    Result := GetViewFileName(AFolder, '');
  end;


  function TDataProvider.GetInfo(const AFolder, AFileName :TString; var Attr :Word; var ASize :Int64; var ATime :Integer) :boolean; {virtual;}
  var
    vFileName :TString;
    vHandle :THandle;
    vSRec :TWin32FindData;
  begin
    Result := False;
    vFileName := GetRealFileName(AFolder, AFileName);

    vHandle := FindFirstFile(PTChar(vFileName), vSRec);
    if vHandle <> INVALID_HANDLE_VALUE then begin
      FindClose(vHandle);

      ASize := MakeInt64(vSRec.nFileSizeLow, vSRec.nFileSizeHigh);
      ATime := FileTimeToDosFileDate(vSRec.ftLastWriteTime);
      Attr  := vSRec.dwFileAttributes;

      Result := True;
    end;
  end;


 {-----------------------------------------------------------------------------}

  function TFileProvider.CanWriteFile :Boolean; {override;}
  begin
    Result := True;
  end;


  procedure TFileProvider.Enumerate(const AFolder :TString); {override;}

    function LocAddItem(const aPath :TString; const aSRec :TWin32FindData) :Boolean; {$ifdef CPUAARCH64}stdcall;{$endif}
    begin
      with aSRec do
        FComparator.AddItem(cFileName, dwFileAttributes, MakeInt64(nFileSizeLow, nFileSizeHigh), FileTimeToDosFileDate(aSRec.ftLastWriteTime));
      Result := True;
    end;

  var
    vFolder :TString;
  begin
    vFolder := MakePath(AFolder);
    WinEnumFiles(vFolder, '*.*', faEnumFilesAndFolders, {$ifdef CPUAARCH64}LocAddItem{$else}LocalAddr(@LocAddItem){$endif});
  end;

 {-----------------------------------------------------------------------------}

  constructor TSVNProvider.CreateEx(const AFolder :TString);
  var
    vPath :TString;
  begin
    Create;

    vPath := ExtractWords(2, MaxInt, AFolder, [':']);
    if vPath <> '' then
      vPath := FarExpandFileName(vPath)
    else
      vPath := FarGetCurrentDirectory;

    FFolder := vPath;
  end;


  function TSVNProvider.GetRealFileName(const AFolder, AFileName :TString) :TString; {override;}
  begin
    Result := AddFileName(AddFileName(AFolder, '.svn\text-base'), AFileName) + '.svn-base';
  end;


  function TSVNProvider.GetViewFileName(const AFolder, AFileName :TString) :TString; {virtual;}
  begin
    Result := 'SVN:' + AddFileName(AFolder, AFileName);
  end;


  procedure TSVNProvider.Enumerate(const AFolder :TString); {override;}

    function LocAddFolder(const aPath :TString; const aSRec :TWin32FindData) :Boolean; {$ifdef CPUAARCH64}stdcall;{$endif}
    var
      vName, vPath :TString;
    begin
      Result := True;
      vName := aSRec.cFileName;
      if StrEqual(vName, '.svn') then
        Exit;

      vPath := AddFileName(AddFileName(APath, vName), '.svn');
      if not WinFolderExists(vPath) then
        Exit;

      with aSRec do
        FComparator.AddItem(vName, dwFileAttributes, 0, 0);
    end;

    function LocAddItem(const aPath :TString; const aSRec :TWin32FindData) :Boolean; {$ifdef CPUAARCH64}stdcall;{$endif}
    begin
      with aSRec do
        FComparator.AddItem(ClearFileExt(cFileName), dwFileAttributes, MakeInt64(nFileSizeLow, nFileSizeHigh), FileTimeToDosFileDate(aSRec.ftLastWriteTime));
      Result := True;
    end;

  var
    vFolder :TString;
  begin
    vFolder := MakePath(AFolder);
    WinEnumFiles(vFolder, '*.*', faEnumFolders, {$ifdef CPUAARCH64}LocAddFolder{$else}LocalAddr(@LocAddFolder){$endif});

    vFolder := AddFileName(vFolder, '.svn\text-base');
    WinEnumFiles(vFolder, '*.*', faEnumFiles, {$ifdef CPUAARCH64}LocAddItem{$else}LocalAddr(@LocAddItem){$endif});
  end;


 {-----------------------------------------------------------------------------}

  constructor TPluginProvider.CreateEx(const AFolder :TString; ASide :Integer); {override;}
  begin
    Create;
    FSide := ASide;
    FActive := FarPanelGetSide = FSide;
    FTitle := FarPanelGetCurrentDirectory(HandleIf(FActive, PANEL_ACTIVE, PANEL_PASSIVE));
  end;


  destructor TPluginProvider.Destroy; {override;}
  var
    I :Integer;
  begin
    ReleaseFiles;
    if FKeepDirs <> nil then
      for I := 0 to FKeepDirs.Count - 1 do
        DeleteTempFolder(FKeepDirs[I]);
    FreeObj(FKeepDirs);
    FreeObj(FKeepNames);
    FreeObj(FReader);
    inherited Destroy;
  end;


  function TPluginProvider.CanRecurse :Boolean; {override;}
  begin
    Result := (FReader <> nil) and FReader.CanOpenFolders;
  end;


  function TPluginProvider.CanGetFile :Boolean; {override;}
  begin
    Result := FRealFile;
  end;


  function TPluginProvider.CanReadFile :Boolean; {override;}
  begin
    Result := FRealFile or IsArchive;
  end;


  function TPluginProvider.IsArchive :Boolean; {override;}
  begin
    Result := FReader <> nil;
  end;


  function TPluginProvider.ExtractFiles(const AFolder :TString; ANames :TStringList; const ADestFolder :TString) :Boolean;
  begin
    Result := (ADestFolder <> '') and FReader.Extract(FReader.Root.FindFolder(AFolder), ANames, ADestFolder);
    if Result then
      DeleteLinks(ADestFolder)
    else
    if not FWarned then begin
      FWarned := True;
      ShowMessage(GetMsgStr(strError), GetMsgStr(strErrReadPanel), FMSG_WARNING or FMSG_MB_OK);
    end;
  end;


  procedure TPluginProvider.PrepareFiles(const AFolder :TString; ANames :TStringList); {override;}
  var
    I, vNum :Integer;
    vDest, vName :TString;
    vFolder :TPanelFolder;
  begin
    if FBatchFolders = nil then begin
      FBatchDir := CreateTempFolder;
      FBatchFolders := TStringList.Create;
      FBatchFolders.Sorted := True;
    end;

    vNum := FBatchFolders.Count + 1;
    vDest := '';
    if FBatchDir <> '' then
      vDest := CreateSubFolder(FBatchDir, Int2Str(vNum));
    FBatchFolders.AddObject('\' + AFolder, Pointer(TIntPtr(vNum)));

    if not ExtractFiles(AFolder, ANames, vDest) then
      Exit;

    { A folder that was not extracted as a folder: renamed, a partition of a disk image...
      Its files will be extracted separately }
    for I := 0 to ANames.Count - 1 do begin
      vName := ANames[I];
      if (vName[Length(vName)] = '\') and not TempFolderExists(AddFileName(vDest, RemoveBackSlash(vName))) then begin
        vFolder := FReader.Root.FindFolder(AddFileName(AFolder, RemoveBackSlash(vName)));
        if vFolder <> nil then
          vFolder.Complex := True;
      end;
    end;
  end;


  procedure TPluginProvider.ReleaseFiles; {override;}
  begin
    DeleteTempFolder(FBatchDir);
    FBatchDir := '';
    FreeObj(FBatchFolders);
  end;


  function GetParentFolder(const AFolder :TString) :TString;
  var
    I :Integer;
  begin
    I := Length(AFolder);
    while (I > 0) and (AFolder[I] <> '\') do
      Dec(I);
    Result := Copy(AFolder, 1, I - 1);
  end;


  function TPluginProvider.NeedRetry(const AFolder :TString) :Boolean; {override;}
  var
    vPath :TString;
    vFolder :TPanelFolder;
  begin
    Result := False;
    if FBatchFolders = nil then
      Exit;
    vPath := AFolder;
    while (vPath <> '') and (FBatchFolders.IndexOf('\' + vPath) = -1) do begin
      vFolder := FReader.Root.FindFolder(vPath);
      if (vFolder <> nil) and vFolder.Complex then begin
        Result := True;
        Exit;
      end;
      vPath := GetParentFolder(vPath);
    end;
  end;


  function TPluginProvider.CanExtractWhole(const AFolder :TString; var ASize :Int64) :Boolean; {override;}
  var
    vFolder :TPanelFolder;
  begin
    Result := True;
    if FReader <> nil then begin
      vFolder := FReader.Root.FindFolder(AFolder);
      Result := (vFolder <> nil) and vFolder.CanExtractWhole(Int64(optArchiveSizeLimit) * 1024 * 1024, ASize);
    end;
  end;


  { Where the files of the folder were extracted }
  function TPluginProvider.GetBatchFolder(const AFolder :TString) :TString;
  var
    vIndex :Integer;
    vPath, vRest :TString;
  begin
    Result := '';
    vPath := AFolder;
    vIndex := FBatchFolders.IndexOf('\' + vPath);
    while (vIndex = -1) and (vPath <> '') do begin
      vPath := GetParentFolder(vPath);
      vIndex := FBatchFolders.IndexOf('\' + vPath);
    end;
    if (vIndex = -1) or (FBatchDir = '') then
      Exit;

    vRest := Copy(AFolder, Length(vPath) + 1, MaxInt);
    if (vRest <> '') and (vRest[1] = '\') then
      Delete(vRest, 1, 1);
    Result := AddFileName(AddFileName(FBatchDir, Int2Str(Integer(TIntPtr(Pointer(FBatchFolders.Objects[vIndex]))))), vRest);
  end;


  { For an archive - name of the extracted file, or '' if it cannot be read }
  function TPluginProvider.GetRealFileName(const AFolder, AFileName :TString) :TString; {override;}
  var
    I :Integer;
    vNames :TStringList;
    vFolder :TString;
  begin
    if FReader = nil then
      Result := inherited GetRealFileName(AFolder, AFileName)
    else
    if FBatchFolders <> nil then
      Result := GetExtractedFile(GetBatchFolder(AFolder), AFileName)
    else begin
      { One file that the user wants to see. It stays until the results are closed:
        an external compare program may still need it }
      if FKeepNames = nil then begin
        FKeepNames := TStringList.Create;
        FKeepDirs := TStringList.Create;
      end;
      I := FKeepNames.IndexOf(AddFileName(AFolder, AFileName));
      if I <> -1 then begin
        Result := GetExtractedFile(FKeepDirs[I]);
        Exit;
      end;

      Result := '';
      vFolder := CreateTempFolder;
      vNames := TStringList.Create;
      try
        try
          vNames.Add(AFileName);
          if ExtractFiles(AFolder, vNames, vFolder) then
            Result := GetExtractedFile(vFolder);
        except
          on E :ECtrlBreak do
            {Nothing};
        end;
      finally
        FreeObj(vNames);
      end;

      if Result <> '' then begin
        { Changes would not get back to the archive }
        SetFileAttributes(PTChar(Result), FILE_ATTRIBUTE_READONLY);
        FKeepNames.Add(AddFileName(AFolder, AFileName));
        FKeepDirs.Add(vFolder);
      end else
        DeleteTempFolder(vFolder);
    end;
  end;


  function TPluginProvider.GetPanelTitle(const AFolder :TString) :TString; {override;}
  begin
    Result := cPlugFakeDrive + FTitle;
    if AFolder <> '' then
      Result := cPlugFakeDrive + AddBackSlash(FTitle) + AFolder;
  end;


  procedure TPluginProvider.AddPanelItem(const AItem :TPluginPanelItem);
  var
    vName :TString;
  begin
   {$ifdef Far3}
    vName := AItem.FileName;
    if (vName = '..') or ((vName = '.') and (FScan <> nil)) then
      Exit;
    if FScan <> nil then
      FScan.AddItem(AItem);
    FComparator.AddItem(vName, AItem.FileAttributes, AItem.FileSize, FileTimeToDosFileDate(AItem.LastWriteTime));
   {$else}
    with AItem.FindData do begin
      vName := cFileName;
      if {(vName <> '.') and} (vName <> '..') then
        FComparator.AddItem(vName, dwFileAttributes, nFileSize, FileTimeToDosFileDate(ftLastWriteTime));
    end;
   {$endif Far3}
  end;


  procedure TPluginProvider.Enumerate(const AFolder :TString); {override;}
  var
    I :Integer;
    vInfo :TPanelInfo;
    vHandle :THandle;
    vItem :PPluginPanelItem;
  begin
    if AFolder <> '' then begin
      { Subfolder of an archive }
      FScan := FReader.Root.FindFolder(AFolder);
      if FScan <> nil then begin
        FScan.BeginScan;
        if FReader.ReadFolder(FScan, AddPanelItem) then begin
          FScan.EndScan;
          Exit;
        end;
      end;
      if ShowMessage(GetMsgStr(strError), Format(GetMsgStr(strErrReadFolder), [AFolder]), FMSG_WARNING or FMSG_MB_OKCANCEL) <> 0 then
        CtrlBreakException;
      Exit;
    end;

    vHandle := HandleIf( FActive, PANEL_ACTIVE, PANEL_PASSIVE );
    FarGetPanelInfo(vHandle, vInfo);

    FRealFile := PFLAGS_REALNAMES and vInfo.Flags <> 0;
    if not FRealFile and (FReader = nil) then
      FReader := CreatePanelReader(vHandle);

    FScan := nil;
    if FReader <> nil then begin
      FScan := FReader.Root;
      FScan.BeginScan;
    end;

    for I := 0 to vInfo.ItemsNumber - 1 do begin
      vItem := FarPanelItem(vHandle, FCTL_GETPANELITEM, I);
      if vItem = nil then
        Break;
      try
        AddPanelItem(vItem^);
      finally
        MemFree(vItem);
      end;
    end;

    if FScan <> nil then
      FScan.EndScan;
  end;


 {-----------------------------------------------------------------------------}
 { TComparator                                                                 }
 {-----------------------------------------------------------------------------}

  constructor TComparator.CreateEx(ASource1, ASource2 :TDataProvider);
  begin
    inherited Create;

    FSources[0] := ASource1;
    ASource1.FComparator := Self;

    FSources[1] := ASource2;
    ASource2.FComparator := Self;

    FResults := TCmpFolder.Create;

    InitMasks;
  end;


  destructor TComparator.Destroy; {override;}
  begin
    FreeObj(FResults);
    FreeObj(FInclMasks);
    FreeObj(FExclMasks);
    inherited Destroy;
  end;


  procedure TComparator.InitMasks;
  var
    vStr :TString;
  begin
    vStr := ExtractWord(1, optScanFileMask, ['|']);
    if vStr <> '' then
      FInclMasks := TFilterMask.CreateFileMask(vStr);

    vStr := ExtractWord(2, optScanFileMask, ['|']);
    if vStr <> '' then
      FExclMasks := TFilterMask.CreateFileMask(vStr);
  end;


  procedure TComparator.InitProgress;
  var
    vSize :TSize;
  begin
    if FSave = 0 then begin
      FSave := FARAPI.SaveScreen(0, 0, -1, -1);
      vSize := FarGetWindowSize;
      FWidth := IntMin(IntMax(vSize.CX div 2, 50), vSize.CX - 2);
    end;
  end;


  procedure TComparator.DoneProgress;
  begin
    if FSave <> 0 then begin
      FARAPI.RestoreScreen(FSave);
      FSave := 0;
    end;
  end;


  procedure TComparator.ShowProgress(const AMess :TString; APerc :Integer; const ATitle :TString = '');
  var
    vMess :TFarStr;
  begin
    if FSave = 0 then
      InitProgress;
    if APerc = -1 then
      vMess := AMess
    else
      vMess := AMess + #10 + GetProgressStr(FWidth, APerc);
    ShowMessage(StrIf(ATitle <> '', ATitle, GetMsgStr(strCompareProgress)), vMess, 0)
  end;


  procedure TComparator.AddItem(const AName :TString; Attr :Word; ASize :Int64; ATime :Integer; ACRC :TCRC = 0);
  var
    vName :TString;
    vNeedPoint :Boolean;
    vIndex, vPos, vLen :Integer;
    vItem :TCmpFileItem;
  begin
//  TraceF('File: %s %s', ['', AName]);
    if optNoScanHidden and (faHidden and Attr <> 0) then
      Exit;

    vName := AName;
    if faDirectory and Attr <> 0 then begin
      { Маска каталогов... }
    end else
    begin
      vNeedPoint := ChrPos('.', vName) = 0;
      if vNeedPoint then
        vName := vName + '.'; { Чтобы работали маски, типа "*."}

      if (FInclMasks <> nil) and not FInclMasks.Check(vName, vPos, vLen) then
        Exit;
      if (FExclMasks <> nil) and FExclMasks.Check(vName, vPos, vLen) then
        Exit;

      if vNeedPoint then
        Delete(vName, Length(vName), 1);
    end;

    if faDirectory and Attr <> 0 then
      vName := vName + '\'
    else
      Inc(FFiles);

    if FCurList.FindKey(Pointer(vName), 0, [foBinary], vIndex) then
      vItem := FCurList[vIndex]
    else begin
      vItem := TCmpFileItem.CreateName(vName);
      vItem.ParentGroup := FCurList;
      FCurList.Insert(vIndex, vItem);
    end;
    vItem.SetInfo(FCurVer, Attr, ASize, ATime, ACRC);
  end;


  procedure TComparator.UpdateProgress1(const AFolder :TString);
  begin
    ShowProgress(
//    Format('Files: %d   Folders: %d   Time: %d sec', [FFiles, FFolders, TickCountDiff(GetTickCount, FStart) div 1000]) + #10 +
      Format(GetMsgStr(strProgressInfo1), [FFiles, FFolders, TickCountDiff(GetTickCount, FStart) div 1000]) + #10 +
      StrLeftAjust(AFolder, FWidth), -1);
  end;


  procedure TComparator.ScanFolders(AList :TCmpFolder; const AFolder1, AFolder2 :TString);
  var
    I :Integer;
    vItem :TCmpFileItem;
    vFolder1, vFolder2 :TString;
  begin
//  TraceF('"%s" <-> "%s"', [AFolder1, AFolder2]);

    FCurList := AList;

    if AFolder1 <> #1 then begin
      AList.Folder1 := FSources[0].MakePath(AFolder1);
      Inc(FFolders);
      if SafeCheck(FLast) then
        UpdateProgress1(AList.Folder1);
      FCurVer := 0;
      FSources[0].Enumerate(AFolder1);
    end;

    if AFolder2 <> #1 then begin
      AList.Folder2 := FSources[1].MakePath(AFolder2);
      Inc(FFolders);
      if SafeCheck(FLast) then
        UpdateProgress1(AList.Folder2);
      FCurVer := 1;
      FSources[1].Enumerate(AFolder2);
    end;

    if optScanRecursive and FSources[0].CanRecurse and FSources[1].CanRecurse then begin
      for I := 0 to AList.Count - 1 do begin
        vItem := AList[I];
        if vItem.IsFolder then begin
          if optNoScanOrphan and not vItem.BothAttr(faPresent) then
            { Пропускаем непарные каталоги }
            Continue;

          vItem.Subs := TCmpFolder.Create;
          vItem.Subs.ParentItem := vItem;

          vFolder1 := #1;
          if (faDirectory and vItem.Attr[0] <> 0) and FSources[0].CanRecurse then
            vFolder1 := AddFileName(AFolder1, RemoveBackSlash(vItem.Name));
          vFolder2 := #1;
          if (faDirectory and vItem.Attr[1] <> 0) and FSources[1].CanRecurse then
            vFolder2 := AddFileName(AFolder2, RemoveBackSlash(vItem.Name));

          ScanFolders(vItem.Subs, vFolder1, vFolder2);
        end;
      end;
    end;
  end;

  procedure TComparator.CompareFolders; {virtual;}
  begin
    InitProgress;
    try
      FFiles := 0;
      FFolders := 0;
      FStart := GetTickCount;

      try
        ScanFolders(FResults, '', '');

        if optScanContents then begin
          if (CanCompareContents and (optScanArchives or not HasArchive)) or CanCompareCRC then
            CompareFolderContents(FResults);
        end;

      except
        on E :ECtrlBreak do
          {Nothing};
        else
          raise;
      end;

    finally
      DoneProgress;
    end;
  end; {CompareFolders}


  function TComparator.ScanItem(AItem :TCmpFileItem) :Boolean;
  var
    vFolder :TString;
    vItem :TCmpFileItem;
  begin
    Result := False;
    if not optScanRecursive or (AItem.Subs <> nil) or not AItem.BothAttr(faPresent or faDirectory) then
      Exit;

    { Relative to the compared folders }
    vFolder := RemoveBackSlash(AItem.Name);
    vItem := AItem.ParentGroup.ParentItem;
    while vItem <> nil do begin
      vFolder := AddFileName(RemoveBackSlash(vItem.Name), vFolder);
      vItem := vItem.ParentGroup.ParentItem;
    end;

    AItem.Subs := TCmpFolder.Create;
    AItem.Subs.ParentItem := AItem;

    InitProgress;
    try
      FFiles := 0;
      FFolders := 0;
      FStart := GetTickCount;
      try
        ScanFolders(AItem.Subs, vFolder, vFolder);
      except
        on E :ECtrlBreak do
          {Nothing};
        else
          raise;
      end;
    finally
      DoneProgress;
    end;
    Result := True;
  end;


  function TComparator.CanCopyFiles :Boolean;
  begin
    Result := FSources[0].CanWriteFile and FSources[1].CanWriteFile;
  end;


  function TComparator.CanGetFile(ASide :Integer) :Boolean;
  begin
    Result := FSources[ASide].CanGetFile;
  end;


  function TComparator.CanCompareContents :Boolean;
  begin
    Result := FSources[0].CanReadFile and FSources[1].CanReadFile;
  end;


  function TComparator.CanReadFile(ASide :Integer) :Boolean;
  begin
    Result := FSources[ASide].CanReadFile;
  end;


  function TComparator.HasArchive :Boolean;
  begin
    Result := FSources[0].IsArchive or FSources[1].IsArchive;
  end;


  function TComparator.CanCompareCRC :Boolean;
  begin
    Result := FSources[0].CanGetCRC and FSources[1].CanGetCRC;
  end;


  procedure TComparator.CompareFolderContents(AFolder :TCmpFolder);
  var
    I :Integer;
    vList :TStringList;
  begin
    vList := TStringList.Create;
    try
      for I := 0 to AFolder.Count - 1 do
        vList.AddObject('',  AFolder[I]);
      CompareFilesContents(AFolder.Folder1, vList);
    finally
      FreeObj(vList);
    end;
  end;


  procedure TComparator.UpdateProgress2(AddSize :Int64);
  begin
    ShowProgress(
//    Format('Files: %s  Size: %s  Time: %d sec', [Int2StrEx(FFiles + 1), Int64ToStrEx(FSize + AddSize), TickCountDiff(GetTickCount, FStart) div 1000]) + #10 +
      Format(GetMsgStr(strProgressInfo2), [Int2StrEx(FFiles + 1), Int64ToStrEx(FSize + AddSize), TickCountDiff(GetTickCount, FStart) div 1000]) + #10 +
      StrLeftAjust(FCurFile, FWidth),
      MulDiv64(FSize + AddSize, 100, FTotSize));
  end;


  function TComparator.NeedCompareFiles(AItem :TCmpFileItem) :Boolean;
  begin
    Result := AItem.Size[0] = AItem.Size[1];
    if not Result and optCompareAsText then
      Result := (optTextFileSizeLimit = 0) or ((AItem.Size[0] < optTextFileSizeLimit) and (AItem.Size[1] < optTextFileSizeLimit));
  end;


  { False for a file in an archive that is over the size limit }
  function TComparator.CanReadItem(AItem :TCmpFileItem) :Boolean;
  var
    I :Integer;
  begin
    Result := True;
    if optArchiveSizeLimit > 0 then
      for I := 0 to 1 do
        if FSources[I].IsArchive and (AItem.Size[I] > Int64(optArchiveSizeLimit) * 1024 * 1024) then
          Result := False;
  end;


  { Reads and compares the files of the item }
  procedure TComparator.CompareItem(AItem :TCmpFileItem);

    { '' if the file was not extracted, or not completely }
    function GetFileToCompare(AVer :Integer) :TString;
    begin
      Result := RealFileName(AItem, AVer);
      if FSources[AVer].IsArchive and (Result <> '') and (GetExtractedSize(Result) <> AItem.Size[AVer]) then
        Result := '';
    end;

  var
    vFileName1, vFileName2 :TString;
  begin
    if SafeCheck(FLast) or (AItem.Size[0] > 1*1024*1024) then
      UpdateProgress2(0);

    vFileName1 := GetFileToCompare(0);
    vFileName2 := GetFileToCompare(1);

    if (vFileName1 = '') or (vFileName2 = '') then
      { Not extracted }
      AItem.Content := ccNoCompare
    else
    if CompareContents(vFileName1, vFileName2, AItem) then
      AItem.Content := ccSame
    else
      AItem.Content := ccDiff;

    Inc(FFiles);
    Inc(FSize, AItem.Size[0]);
  end;


  { Compares AList with files from archives. They are extracted in batches: every call of the plugin
    unpacks a solid archive from the start, so a folder is extracted as a whole if possible,
    together with the files next to it. }
  procedure TComparator.CompareArchives(AList :TStringList);
  var
    vGroups :TObjList;        { Names to extract from one folder, TStringList }
    vFolders :TExList;        { ...and the folders, TCmpFolder }
    vItems :TExList;          { Files to compare }
    vSize :Int64;
    vRetry :Boolean;

    procedure ClearMarks(AFolder :TCmpFolder);
    var
      I :Integer;
      vItem :TCmpFileItem;
    begin
      for I := 0 to AFolder.Count - 1 do begin
        vItem := AFolder[I];
        vItem.NeedRead := False;
        if vItem.Subs <> nil then
          ClearMarks(vItem.Subs);
      end;
    end;


    procedure MarkItem(AItem :TCmpFileItem);
    var
      I :Integer;
    begin
      if not AItem.BothAttr(faPresent) then
        Exit;
      if not AItem.HasAttr(faDirectory) then begin
        if not NeedCompareFiles(AItem) then
          AItem.Content := ccDiff
        else
        if not CanReadItem(AItem) then
          AItem.Content := ccNoCompare
        else
          AItem.NeedRead := True;
      end;
      if AItem.BothAttr(faDirectory) and (AItem.Subs <> nil) then
        for I := 0 to AItem.Subs.Count - 1 do
          MarkItem(AItem.Subs[I]);
    end;


    { How much must be read from the archives }
    function GetSize(AItem :TCmpFileItem) :Int64;
    var
      I :Integer;
    begin
      Result := 0;
      for I := 0 to 1 do
        if FSources[I].IsArchive then
          Inc(Result, AItem.Size[I]);
    end;


    function GetNeeded(AFolder :TCmpFolder; var ASize :Int64) :Boolean;
    var
      I :Integer;
      vItem :TCmpFileItem;
    begin
      Result := False;
      for I := 0 to AFolder.Count - 1 do begin
        vItem := AFolder[I];
        if vItem.NeedRead then begin
          Result := True;
          Inc(ASize, GetSize(vItem));
        end else
        if vItem.Subs <> nil then
          if GetNeeded(vItem.Subs, ASize) then
            Result := True;
      end;
    end;


    procedure Flush;
    var
      I, J :Integer;
      vItem :TCmpFileItem;
      vFolder :TCmpFolder;
    begin
      try
        for J := 0 to 1 do
          if FSources[J].IsArchive then
            for I := 0 to vGroups.Count - 1 do begin
              vFolder := TCmpFolder(vFolders[I]);
              FCurFile := vFolder.GetFolder(J);
              if SafeCheck(FLast) then
                UpdateProgress2(0);
              FSources[J].PrepareFiles(vFolder.GetFolder(J), TStringList(vGroups[I]));
            end;

        for I := 0 to vItems.Count - 1 do begin
          vItem := TCmpFileItem(vItems[I]);
          if FSources[0].NeedRetry(vItem.ParentGroup.Folder1) or FSources[1].NeedRetry(vItem.ParentGroup.Folder2) then
            vRetry := True
          else begin
            vItem.NeedRead := False;
            FCurFile := AddFileName(vItem.ParentGroup.GetFolder(IntIf(FSources[0].IsArchive, 0, 1)), vItem.Name);
            CompareItem(vItem);
          end;
        end;

      finally
        FSources[0].ReleaseFiles;
        FSources[1].ReleaseFiles;
        vGroups.FreeAll;
        vFolders.Clear;
        vItems.Clear;
        vSize := 0;
      end;
    end;


    procedure AddFiles(AItem :TCmpFileItem);
    var
      I :Integer;
    begin
      if AItem.NeedRead then
        vItems.Add(AItem)
      else
      if AItem.Subs <> nil then
        for I := 0 to AItem.Subs.Count - 1 do
          AddFiles(AItem.Subs[I]);
    end;


    { AItem - a file, or a folder to extract as a whole }
    procedure AddToBatch(AItem :TCmpFileItem; ASize :Int64);
    begin
      if (vItems.Count > 0) and (vSize + ASize > cBatchSize) then
        Flush;
      if (vFolders.Count = 0) or (Pointer(vFolders[vFolders.Count - 1]) <> Pointer(AItem.ParentGroup)) then begin
        vFolders.Add(AItem.ParentGroup);
        vGroups.Add(TStringList.Create);
      end;
      TStringList(vGroups[vGroups.Count - 1]).Add(AItem.Name);
      AddFiles(AItem);
      Inc(vSize, ASize);
    end;


    procedure AddFolder(AFolder :TCmpFolder);
    var
      I, J, vCount :Integer;
      vItem :TCmpFileItem;
      vNeed, vWhole :Int64;
      vOk :Boolean;
      vRest :array of TCmpFolder;
    begin
      vCount := 0;
      SetLength(vRest, AFolder.Count);
      for I := 0 to AFolder.Count - 1 do begin
        vItem := AFolder[I];
        if vItem.NeedRead then
          AddToBatch(vItem, GetSize(vItem))
        else
        if vItem.Subs <> nil then begin
          vNeed := 0;
          if not GetNeeded(vItem.Subs, vNeed) then
            Continue;
          vWhole := 0;
          vOk := True;
          for J := 0 to 1 do
            vOk := vOk and FSources[J].CanExtractWhole(vItem.Subs.GetFolder(J), vWhole);
          { Not if it is too big, or too much of it is not needed }
          if vOk and (vWhole <= cBatchSize) and (vWhole <= vNeed * 2 + cExtraSize) then
            AddToBatch(vItem, vWhole)
          else begin
            vRest[vCount] := vItem.Subs;
            Inc(vCount);
          end;
        end;
      end;
      for I := 0 to vCount - 1 do
        AddFolder(vRest[I]);
    end;

  var
    I :Integer;
  begin
    vGroups := nil; vFolders := nil; vItems := nil;
    try
      vGroups := TObjList.Create;
      vFolders := TExList.Create;
      vItems := TExList.Create;
      vSize := 0;

      ClearMarks(FResults);
      for I := 0 to AList.Count - 1 do
        MarkItem(AList.Objects[I] as TCmpFileItem);

      { Every next pass extracts at least one folder separately, see NeedRetry }
      repeat
        vRetry := False;
        AddFolder(FResults);
        if vItems.Count > 0 then
          Flush;
      until not vRetry;

    finally
      FreeObj(vItems);
      FreeObj(vFolders);
      if vGroups <> nil then
        vGroups.FreeAll;
      FreeObj(vGroups);
    end;
  end;


  procedure TComparator.CompareFilesContents(const ABaseFolder :TString; AList :TStringList);
  var
    vCompareCRC :Boolean;
    vBaseLen :Integer;

    procedure CompareFile(AItem :TCmpFileItem);
    var
      I :Integer;
    begin
      if not AItem.BothAttr(faPresent) then
        Exit;

      if not AItem.HasAttr(faDirectory) then begin
        if not NeedCompareFiles(AItem) then
          { Не совпадает размер - незачем сравнивать }
          AItem.Content := ccDiff
        else
        if vCompareCRC then begin
          if AItem.CRCs[0] = AItem.CRCs[1] then
            AItem.Content := ccSame
          else
            AItem.Content := ccDiff;
        end else
        begin
          {!!!}
          if ABaseFolder = '' then
            FCurFile := AItem.FName
          else
            FCurFile := Copy(AItem.GetFullFileName(0), vBaseLen + 1, MaxInt);

          CompareItem(AItem);
        end;

      end;
      if AItem.BothAttr(faDirectory) and (AItem.Subs <> nil) then
        for I := 0 to AItem.Subs.Count - 1 do
          CompareFile(AItem.Subs[I]);
    end;


    procedure CalcFile(AItem :TCmpFileItem; var ACount :Integer; var ASize :Int64);
    var
      I :Integer;
    begin
      if not AItem.BothAttr(faPresent) then
        Exit;
      if not AItem.HasAttr(faDirectory) and NeedCompareFiles(AItem) and CanReadItem(AItem) then begin
        Inc(ACount);
        Inc(ASize, AItem.Size[0]);
      end;
      if AItem.BothAttr(faDirectory) and (AItem.Subs <> nil) then
        for I := 0 to AItem.Subs.Count - 1 do
          CalcFile(AItem.Subs[I], ACount, ASize);
    end;

  var
    I :Integer;
  begin
    InitProgress;
    try
      FStart := GetTickCount;

      vCompareCRC := CanCompareCRC;

      vBaseLen := Length(ABaseFolder);
      if (vBaseLen > 0) and (ABaseFolder[vBaseLen] <> '\') then
        Inc(vBaseLen);

      FTotFiles := 0; FTotSize := 0;
      for I := 0 to AList.Count - 1 do
        CalcFile(AList.Objects[I] as TCmpFileItem, FTotFiles, FTotSize);

      try
        FFiles := 0; FSize := 0;
        if HasArchive and not vCompareCRC then
          CompareArchives(AList)
        else
          for I := 0 to AList.Count - 1 do
            CompareFile(AList.Objects[I] as TCmpFileItem);
      except
        on E :ECtrlBreak do
          {Nothing};
        else
          raise;
      end;

    finally
      DoneProgress;
    end;
  end; {CompareFilesContents}


  function TComparator.RealFileName(AItem :TCmpFileItem; AVer :Integer) :TString;
  begin
    Result := FSources[AVer].GetRealFileName(AItem.ParentGroup.GetFolder(AVer), AItem.Name);
  end;

  function TComparator.ViewFileName(AItem :TCmpFileItem; AVer :Integer) :TString;
  begin
    Result := FSources[AVer].GetViewFileName(AItem.ParentGroup.GetFolder(AVer), AItem.Name);
  end;

  function TComparator.ViewFileName(const AFolder, AName :TString; AVer :Integer) :TString;
  begin
    Result := FSources[AVer].GetViewFileName(AFolder, AName);
  end;

  function TComparator.PanelTitle(const AFolder :TString; AVer :Integer) :TString;
  begin
    Result := FSources[AVer].GetPanelTitle(AFolder);
  end;


 {-----------------------------------------------------------------------------}

  function TComparator.CompareContents(const AFileName1, AFileName2 :TString; AItem :TCmpFileItem) :Boolean;
  begin
    { Same bytes - same text, and this check is several times faster }
    Result := (AItem.Size[0] = AItem.Size[1]) and CompareContentsBin(AFileName1, AFileName2);
    if not Result and optCompareAsText and (AItem.Size[0] < cMaxTextSize) and (AItem.Size[1] < cMaxTextSize) and
      ((optTextFileSizeLimit = 0) or ((AItem.Size[0] < optTextFileSizeLimit) and (AItem.Size[1] < optTextFileSizeLimit)))
    then
      Result := CompareContentsText(AFileName1, AFileName2);
  end;


  function TComparator.CompareContentsText(const AFileName1, AFileName2 :TString) :Boolean;

    function LocCompare(AText1, AText2 :TText) :Boolean;
    var
      vRow1, vRow2 :Integer;
    begin
      Result := False;

      vRow1 := 0;
      vRow2 := 0;
      while True do begin

        if optTextIgnoreEmptyLine then begin
          while (vRow1 < AText1.Count) and RowIsEmpty( AText1.StrPtrs[vRow1] ) do
            Inc(vRow1);
          while (vRow2 < AText2.Count) and RowIsEmpty( AText2.StrPtrs[vRow2] ) do
            Inc(vRow2);
        end;

        if (vRow1 >= AText1.Count) or (vRow2 >= AText2.Count) then
          Break;

        if CompareStrEx(AText1.StrPtrs[vRow1], AText2.StrPtrs[vRow2]) <> scrEqual then
          Exit;

        Inc(vRow1);
        Inc(vRow2);
      end;

      Result := (vRow1 = AText1.Count) and (vRow2 = AText2.Count);
    end;

  var
    vStr1, vStr2 :TString;
    vFile1, vFile2 :TText;
    vFormat :TStrFileFormat;
  begin
//  TraceF('CompareTxt: %s <-> %s', [ AFileName1, AFileName2 ]);

    vFile1 := nil; vFile2 := nil;
    try
      vStr1 := LoadTextStr(AFileName1, sffAuto, vFormat);
      vStr2 := LoadTextStr(AFileName2, sffAuto, vFormat);

      if (ChrPos(#0, vStr1) > 0) or (ChrPos(#0, vStr2) > 0) then begin
        { Сравниваем как двоичные файлы }
        Result := vStr1 = vStr2;
        Exit;
      end;

      vFile1 := TText.CreateStr(vStr1, 0);
      vStr1 := '';

      vFile2 := TText.CreateStr(vStr2, 0);
      vStr2 := '';

      Result := LocCompare(vFile1, vFile2);

    finally
      FreeObj(vFile1);
      FreeObj(vFile2);
    end;
  end;


  function TComparator.CompareContentsBin(const AFileName1, AFileName2 :TString) :Boolean;
  var
    vFile1, vFile2 :THandle;
    vFileSize, vRestSize :Int64;
    vPart :Integer;
    vLast :DWORD;
  begin
    Result := False;
//  TraceF('CompareBin: %s <-> %s', [ AFileName1, AFileName2 ]);

    if vTmpBuf1 = nil then begin
      vTmpBuf1 := VirtualAlloc(nil, cTmpBufSize, MEM_COMMIT, PAGE_READWRITE);
      vTmpBuf2 := VirtualAlloc(nil, cTmpBufSize, MEM_COMMIT, PAGE_READWRITE);
    end;

    vFile1 := INVALID_HANDLE_VALUE; vFile2 := INVALID_HANDLE_VALUE;
    try
      vFile1 := CreateFile(PTChar(AFileName1), GENERIC_READ, FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL or FILE_FLAG_SEQUENTIAL_SCAN {or FILE_FLAG_NO_BUFFERING}, 0);
      if vFile1 = INVALID_HANDLE_VALUE then
        Exit;

      vFile2 := CreateFile(PTChar(AFileName2), GENERIC_READ, FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL or FILE_FLAG_SEQUENTIAL_SCAN {or FILE_FLAG_NO_BUFFERING}, 0);
      if vFile2 = INVALID_HANDLE_VALUE then
        Exit;

      vLast := GetTickCount;
      vFileSize := FileSize(vFile1);
      if FileSize(vFile2) <> vFileSize then
        Exit;
      vRestSize := vFileSize;
      while vRestSize > 0 do begin

        if SafeCheck(vLast) then
          UpdateProgress2(vFileSize - vRestSize);

        {!!!}
        vPart := cTmpBufSize;
        if vPart > vRestSize then
          vPart := vRestSize;

        if FileRead(vFile1, vTmpBuf1^, vPart) <> vPart then
          Exit;
        if FileRead(vFile2, vTmpBuf2^, vPart) <> vPart then
          Exit;

        if MemCompare(vTmpBuf1, vTmpBuf2, vPart) < vPart then begin
          NOP;
          Exit;
        end;

        Dec(vRestSize, vPart);
      end;
      Result := True;

    finally
      if vFile1 <> INVALID_HANDLE_VALUE then
        FileClose(vFile1);
      if vFile2 <> INVALID_HANDLE_VALUE then
        FileClose(vFile2);
    end;
  end;


  function TComparator.CompareContentsCRC(const AFileName1, AFileName2 :TString) :Boolean;

    function LocCalc(const AFileName :TString; var ACRC :TCRC) :Boolean;
    var
      vFile :THandle;
      vPart :Integer;
      vSize :Int64;
      vLast :DWORD;
    begin
      Result := False;

      vFile := CreateFile(PTChar(AFileName), GENERIC_READ, FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL or FILE_FLAG_SEQUENTIAL_SCAN {or FILE_FLAG_NO_BUFFERING}, 0);
      if vFile = INVALID_HANDLE_VALUE then
        Exit;

      try
        ACRC  := 0;
        vLast := GetTickCount;
        vSize := FileSize(vFile);
        while vSize > 0 do begin
          SafeCheck(vLast);

          vPart := cTmpBufSize;
          if vPart > vSize then
            vPart := vSize;

          if FileRead(vFile, vTmpBuf1^, vPart) <> vPart then
            Exit;

          AddCRC(ACRC, vTmpBuf1^, vPart);

          Dec(vSize, vPart);
        end;
        Result := True;

      finally
        FileClose(vFile);
      end;
    end;

  var
    vCRC1, vCRC2 :TCRC;
  begin
    Result := False;
//  TraceF('CompareCRC: %s <-> %s', [ AFileName1, AFileName2 ]);

    if vTmpBuf1 = nil then
//    vTmpBuf1 := GlobalAllocMem(HeapAllocFlags, cTmpBufSize);
      vTmpBuf1 := VirtualAlloc(nil, cTmpBufSize, MEM_COMMIT, PAGE_READWRITE);

    if not LocCalc(AFileName1, vCRC1) then
      Exit;
    if not LocCalc(AFileName2, vCRC2) then
      Exit;

    Result := vCRC1 = vCRC2;
  end;


 {-----------------------------------------------------------------------------}

  function TComparator.UpdateItemInfo(AItem :TCmpFileItem) :Boolean;

    procedure LocUpdateInfo(AVer :Integer);
    var
      vPath :TString;
      vAttr :Word;
      vSize :TInt64;
      vTime :Integer;
    begin
      vPath := AItem.ParentGroup.GetFolder(AVer);
      if vPath <> '' then
        if FSources[AVer].GetInfo(vPath, AItem.Name, vAttr, vSize, vTime) then
          AItem.SetInfo(AVer, vAttr, vSize, vTime, 0)
        else begin
          AItem.SetInfo(AVer, 0, 0, 0, 0);
          AItem.Attr[AVer] := 0;
        end;
    end;

  var
    vOldTime :array[0..1] of Integer;
    vOldSize :array[0..1] of Int64;
    vOldAttr :array[0..1] of Word;
  begin
    with AItem do begin
      vOldTime[0] := Time[0]; vOldTime[1] := Time[1];
      vOldSize[0] := Size[0]; vOldSize[1] := Size[1];
      vOldAttr[0] := Attr[0]; vOldAttr[1] := Attr[1];
    end;

    if CanGetFile(0) then
      LocUpdateInfo(0);
    if CanGetFile(1) then
      LocUpdateInfo(1);

    with AItem do begin
      Result :=
        ((vOldTime[0] <> Time[0]) or (vOldTime[1] <> Time[1])) or
        ((vOldSize[0] <> Size[0]) or (vOldSize[1] <> Size[1])) or
        ((vOldAttr[0] <> Attr[0]) or (vOldAttr[1] <> Attr[1]));
    end;

    if Result then
      AItem.Content := ccNoCompare;
  end;


 {-----------------------------------------------------------------------------}
 {                                                                             }
 {-----------------------------------------------------------------------------}

  procedure UpdateFolderDidgets(AList :TCmpFolder);
  var
    I :Integer;
    vItem :TCmpFileItem;
  begin
    AList.SameCount := 0;
    AList.DiffCount := 0;
    AList.UncompCount := 0;
    AList.OrphanCount[0] := 0;
    AList.OrphanCount[1] := 0;

    for I := 0 to AList.Count - 1 do begin
      vItem := AList[I];

      if vItem.BothAttr(faPresent) then begin

        if vItem.BothAttr(faDirectory) then begin
          { С обоих сторон каталоги... }
          {...}
        end else
        begin
          { С обоих сторон файлы (смешанный вариант невозможен) }
          if vItem.IsDifferent then
            Inc(AList.DiffCount)
          else begin
            if optCompareContents and (vItem.Content = ccNoCompare) then
              Inc(AList.UncompCount)
            else
              Inc(AList.SameCount)
          end;
        end;

      end else
      begin
        if faPresent and vItem.Attr[0] <> 0 then
          Inc(AList.OrphanCount[0])
        else
          Inc(AList.OrphanCount[1]);
      end;

      if vItem.IsFolder and (vItem.Subs <> nil) then begin
        UpdateFolderDidgets(vItem.Subs);

        Inc(AList.SameCount, vItem.Subs.SameCount);
        Inc(AList.DiffCount, vItem.Subs.DiffCount);
        Inc(AList.UncompCount, vItem.Subs.UncompCount);
        Inc(AList.OrphanCount[0], vItem.Subs.OrphanCount[0]);
        Inc(AList.OrphanCount[1], vItem.Subs.OrphanCount[1]);
      end;
    end;
  end;



initialization

finalization
//GlobalFreeMem(vTmpBuf1);
//GlobalFreeMem(vTmpBuf2);
  if vTmpBuf1 <> nil then
    VirtualFree(vTmpBuf1, cTmpBufSize, MEM_DECOMMIT);
  if vTmpBuf2 <> nil then
    VirtualFree(vTmpBuf2, cTmpBufSize, MEM_DECOMMIT);
end.



