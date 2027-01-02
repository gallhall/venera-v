; Shared single-window installer UI for Venera-V (x64 & ARM64).
; Included by windows/build.iss.
[CustomMessages]
chinesesimplified.VeneraSetupTitle=Venera-V 安装程序
chinesesimplified.VeneraAppTagline=简洁、现代的 Windows 桌面阅读器
chinesesimplified.VeneraInstallNow=立即安装
chinesesimplified.VeneraCustomOptions=自定义选项
chinesesimplified.VeneraHideOptions=收起选项
chinesesimplified.VeneraScopeCurrentUser=仅为当前用户
chinesesimplified.VeneraScopeAllUsers=为所有用户
chinesesimplified.VeneraLabelLocation=安装位置
chinesesimplified.VeneraLabelShortcuts=快捷方式
chinesesimplified.VeneraReviewShortcuts=下一步确认快捷方式
chinesesimplified.VeneraBrowseBtn=浏览...
chinesesimplified.VeneraBrowseTitle=选择安装位置
chinesesimplified.VeneraCreateDesktopShortcut=创建桌面快捷方式
chinesesimplified.VeneraCreateStartMenuShortcut=创建开始菜单快捷方式
chinesesimplified.VeneraInstallingTitle=正在安装 Venera-V...
chinesesimplified.VeneraFinishingTitle=正在完成安装...
chinesesimplified.VeneraExtractingPrefix=正在解压：%1
chinesesimplified.VeneraUpgradeTip=覆盖升级时自动保留已有配置与目录记忆
chinesesimplified.VeneraCancelBtn=取消
chinesesimplified.VeneraReadyTitle=Venera-V 已安装完成
chinesesimplified.VeneraLaunchApp=启动 Venera-V
chinesesimplified.VeneraCloseBtn=关闭
chinesesimplified.VeneraInstalledTo=安装目录：%1
english.VeneraSetupTitle=Venera-V Setup
english.VeneraAppTagline=Clean, modern desktop reader for Windows
english.VeneraInstallNow=Install Now
english.VeneraCustomOptions=Custom options
english.VeneraHideOptions=Hide options
english.VeneraScopeCurrentUser=Current user
english.VeneraScopeAllUsers=All users
english.VeneraLabelLocation=Location
english.VeneraLabelShortcuts=Shortcuts
english.VeneraReviewShortcuts=Review shortcuts on the next page
english.VeneraBrowseBtn=Browse...
english.VeneraBrowseTitle=Select installation folder
english.VeneraCreateDesktopShortcut=Desktop shortcut
english.VeneraCreateStartMenuShortcut=Start Menu shortcut
english.VeneraInstallingTitle=Installing Venera-V...
english.VeneraFinishingTitle=Finishing installation...
english.VeneraExtractingPrefix=Extracting: %1
english.VeneraUpgradeTip=Upgrades preserve existing settings & path
english.VeneraCancelBtn=Cancel
english.VeneraReadyTitle=Venera-V is ready to use
english.VeneraLaunchApp=Launch Venera-V
english.VeneraCloseBtn=Close
english.VeneraInstalledTo=Installed to: %1

[Code]
const
  { Neutral Windows 11 Fluent palette (BGR format for Delphi/Pascal Script TColor) }
  CLR_WHITE        = $FFFFFF;
  CLR_SURFACE_ALT  = $F6F6F6;
  CLR_BORDER       = $D1D1D1;
  CLR_DIVIDER_DRW  = $E5E5E5;
  CLR_TEXT_MAIN    = $1A1A1A;
  CLR_TEXT_SUB     = $5C5C5C;
  CLR_TEXT_MUTED   = $767676;
  CLR_ACCENT       = $C06700; { #0067C0 }
  CLR_ACCENT_HOVER = $A15B00; { #005BA1 }
  CLR_ACCENT_PRESS = $8F4C00; { #004C8F }
  CLR_SUCCESS      = $107C10; { #107C10 }
  CLR_BTN_HOVER    = $F3F3F3;
  CLR_BTN_PRESS    = $E8E8E8;

  WIN_W          = 460;
  WIN_H_COMPACT  = 328;
  WIN_H_EXPANDED = 432;
  BOTTOMBAR_H    = 44;

  PBS_SMOOTH = 1;
  PBM_SETBARCOLOR = $0409;
  PBM_SETBKCOLOR = $2001;
  WS_BORDER = $00800000;
  WS_EX_EDGES = $00020200; { WS_EX_STATICEDGE or WS_EX_CLIENTEDGE }
  GWL_WNDPROC      = -4;

  DWMWA_WINDOW_CORNER_PREFERENCE = 33;
  DWMWCP_ROUND                   = 2;

  IMAGE_ICON     = 1;
  DI_NORMAL      = $0003;

  UI_STATE_READY    = 0;
  UI_STATE_PROGRESS = 1;
  UI_STATE_DONE     = 2;

type
  TBtnStyle = (bsPrimary, bsSecondary);

  TStyledButton = record
    Control: TNewButton;
    Focused: Boolean;
    Bg: TBitmapImage;
    CaptionLbl: TLabel;
    Style: TBtnStyle;
    Hovered: Boolean;
    Pressed: Boolean;
  end;

var
  GSurface: TPanel;
  GNativeWidth, GNativeHeight: Integer;
  GCurrentState: Integer;
  GAnimationStart: Cardinal;
  GFromHeight, GToHeight: Integer;
  GAnimating: Boolean;
  GFadeIn, GFadeOut, GOpened, GMotion: Boolean;
  GFadeStart, GProgressTick: Cardinal;
  GLastPercent: Integer;
  GExpanded: Boolean;
  GSkipCloseConfirm: Boolean;
  GOldWndProc: LongWord;
  GHookedHandle: HWND;
  GCallbackAddr: LongWord;

  { Layout containers }
  GLangIsZh: Boolean;

  GHeaderIcon: TBitmapImage;
  GHeaderName: TLabel;
  GHeaderMeta: TLabel;
  GHeaderTagline: TLabel;

  { State 01 / 02 controls }
  GMainInstallBtn: TStyledButton;
  GSummaryLbl: TLabel;
  GStartBottomLine: TPanel;
  GStartBottomBar: TPanel;
  GToggleBtn: TNewButton;
  GToggleLbl, GToggleArrow: TLabel;

  { Drawer controls (State 02) }
  GDrawerLine: TPanel;
  GDrawerPanel: TPanel;
  GLocLabel: TLabel;
  GDirEdit: TNewEdit;
  GBrowseBtn: TStyledButton;
  GShortcutLabel: TLabel;
  GDesktopCheck: TNewCheckBox;
  GStartMenuCheck: TNewCheckBox;
  GDesktopChanged, GStartMenuChanged: Boolean;
  GNativeTasks: Boolean;

  { State 03 controls (Progress) }
  GProgStatusLbl: TLabel;
  GProgPercentLbl: TLabel;
  GProgTrack: TNewProgressBar;
  GProgFileLbl: TLabel;
  GProgBottomLine: TPanel;
  GProgBottomBar: TPanel;
  GProgTipLbl: TLabel;
  GCancelBtn: TStyledButton;

  { State 04 controls (Finished) }
  GDoneRow: TPanel;
  GDoneCheck: TBitmapImage;
  GDoneLbl: TLabel;
  GLaunchBtn: TStyledButton;
  GDoneCloseBtn: TStyledButton;
  GDoneBottomLine: TPanel;
  GDoneBottomBar: TPanel;
  GDonePathLbl: TLabel;

function GetWindowLongW(hWnd: HWND; nIndex: Integer): LongWord;
  external 'GetWindowLongW@user32.dll stdcall';
function SetOpacity(hWnd: HWND; Color: LongWord; Alpha: Byte; Flags: LongWord): BOOL;
  external 'SetLayeredWindowAttributes@user32.dll stdcall';
function GetAnimationSetting(Action, Param: Cardinal; var Enabled: Integer; Update: Cardinal): BOOL;
  external 'SystemParametersInfoW@user32.dll stdcall';

function SetWindowLongW(hWnd: HWND; nIndex: Integer; dwNewLong: LongWord): LongWord;
  external 'SetWindowLongW@user32.dll stdcall';

function CallWindowProcW(lpPrevWndFunc: LongWord; hWnd: HWND; Msg: Cardinal;
  wParam: LongWord; lParam: LongWord): Longint;
  external 'CallWindowProcW@user32.dll stdcall';

function GetTickCount: Cardinal;
  external 'GetTickCount@kernel32.dll stdcall';

function StartTimer(Wnd: HWND; Id, Interval, Callback: LongWord): LongWord;
  external 'SetTimer@user32.dll stdcall';
function StopTimer(Wnd: HWND; Id: LongWord): BOOL;
  external 'KillTimer@user32.dll stdcall';

function DrawIconEx(hdc: THandle; xLeft, yTop: Integer; hIcon: THandle;
  cxWidth, cyWidth: Integer; istepIfAniCur: Cardinal; hbrFlickerFreeDraw: THandle;
  diFlags: Cardinal): BOOL;
  external 'DrawIconEx@user32.dll stdcall';

function DwmSetWindowAttribute(hwnd: HWND; dwAttribute: Cardinal;
  var pvAttribute: Integer; cbAttribute: Cardinal): Longint;
  external 'DwmSetWindowAttribute@dwmapi.dll stdcall delayload';

function UIFontName: String;
begin
  if GLangIsZh then
    Result := 'Microsoft YaHei UI'
  else
    Result := 'Segoe UI';
end;

function CompactPathText(const S: String; MaxChars: Integer): String;
var
  HeadLen, TailLen: Integer;
begin
  if Length(S) <= MaxChars then
  begin
    Result := S;
    Exit;
  end;
  if MaxChars < 12 then
  begin
    Result := Copy(S, 1, MaxChars);
    Exit;
  end;
  HeadLen := (MaxChars - 3) div 3;
  if HeadLen < 6 then HeadLen := 6;
  TailLen := MaxChars - 3 - HeadLen;
  Result := Copy(S, 1, HeadLen) + '...' + Copy(S, Length(S) - TailLen + 1, TailLen);
end;

function FormatScopeSummary: String;
var
  ScopeText, DirText: String;
begin
  if IsAdminInstallMode then
    ScopeText := CustomMessage('VeneraScopeAllUsers')
  else
    ScopeText := CustomMessage('VeneraScopeCurrentUser');
  DirText := CompactPathText(Trim(GDirEdit.Text), 48);
  Result := ScopeText + ' · ' + DirText;
end;

procedure ApplyWin11Corners;
var
  Pref: Integer;
begin
  try
    Pref := DWMWCP_ROUND;
    DwmSetWindowAttribute(WizardForm.Handle, DWMWA_WINDOW_CORNER_PREFERENCE, Pref, 4);
  except
  end;
end;

function MakeRect(ALeft, ATop, ARight, ABottom: Integer): TRect;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Right := ARight;
  Result.Bottom := ABottom;
end;

procedure DrawStyledButton(var Btn: TStyledButton);
var
  W, H, R: Integer;
  FillColor, BorderColor, TextColor: TColor;
begin
  W := Btn.Bg.Width;
  H := Btn.Bg.Height;
  R := ScaleX(8);
  if R < 4 then R := 4;

  if Btn.Style = bsPrimary then
  begin
    if Btn.Pressed then
      FillColor := CLR_ACCENT_PRESS
    else if Btn.Hovered then
      FillColor := CLR_ACCENT_HOVER
    else
      FillColor := CLR_ACCENT;
    BorderColor := FillColor;
    TextColor := CLR_WHITE;
  end
  else
  begin
    if Btn.Pressed then
      FillColor := CLR_BTN_PRESS
    else if Btn.Hovered then
      FillColor := CLR_BTN_HOVER
    else
      FillColor := CLR_WHITE;
    BorderColor := CLR_BORDER;
    TextColor := CLR_TEXT_MAIN;
  end;

  Btn.Bg.Bitmap.Width := W;
  Btn.Bg.Bitmap.Height := H;
  with Btn.Bg.Bitmap.Canvas do
  begin
    Brush.Style := bsSolid;
    Brush.Color := CLR_WHITE;
    if (Btn.Bg.Parent <> nil) and (Btn.Bg.Parent is TPanel) then
      Brush.Color := TPanel(Btn.Bg.Parent).Color;
    FillRect(MakeRect(0, 0, W, H));

    Brush.Color := FillColor;
    Pen.Style := psSolid;
    Pen.Width := 1;
    Pen.Color := BorderColor;
    RoundRect(0, 0, W, H, R, R);
    if Btn.Focused then
    begin
      Pen.Color := TextColor;
      Pen.Width := ScaleX(2);
      RoundRect(ScaleX(3), ScaleY(3), W - ScaleX(3), H - ScaleY(3), R, R);
    end;
  end;

  Btn.CaptionLbl.Font.Color := TextColor;
  Btn.CaptionLbl.Font.Name := UIFontName;
end;

{ Keep a real button for keyboard navigation and assistive technology.
  The child panel draws the original artwork over its client area. }
function ButtonFace(var Button: TNewButton; Host: TPanel; X, Y, W, H: Integer;
  const Text: String; Click: TNotifyEvent): TPanel;
begin
  Button := TNewButton.Create(WizardForm);
  Button.Parent := Host;
  Button.SetBounds(X, Y, W, H);
  Button.Caption := Text;
  Button.TabStop := True;
  Button.OnClick := Click;
  Result := TPanel.Create(WizardForm);
  Result.Parent := Button;
  Result.Align := alClient;
  Result.BevelOuter := bvNone;
  Result.ParentBackground := False;
  Result.Color := Host.Color;
  Result.OnClick := Click;
end;

procedure CreateStyledButton(var Btn: TStyledButton; ParentCtrl: TPanel;
  ALeft, ATop, AWidth, AHeight: Integer; const ACaption: String;
  AStyle: TBtnStyle; AFontSize: Integer; ABold: Boolean; AOnClick: TNotifyEvent);
var
  Face: TPanel;
begin
  Face := ButtonFace(Btn.Control, ParentCtrl, ALeft, ATop, AWidth, AHeight, ACaption, AOnClick);
  Btn.Style := AStyle;
  Btn.Hovered := False;
  Btn.Pressed := False;

  Btn.Bg := TBitmapImage.Create(WizardForm);
  Btn.Bg.Parent := Face;
  Btn.Bg.Width := AWidth;
  Btn.Bg.Height := AHeight;
  Btn.Bg.Cursor := crHand;
  Btn.Bg.Stretch := False;
  Btn.Bg.OnClick := AOnClick;

  Btn.CaptionLbl := TLabel.Create(WizardForm);
  Btn.CaptionLbl.Parent := Face;
  Btn.CaptionLbl.Width := AWidth;
  Btn.CaptionLbl.Height := AHeight;
  Btn.CaptionLbl.AutoSize := False;
  Btn.CaptionLbl.Alignment := taCenter;
  Btn.CaptionLbl.Layout := tlCenter;
  Btn.CaptionLbl.Transparent := True;
  Btn.CaptionLbl.ShowAccelChar := False;
  Btn.CaptionLbl.Caption := ACaption;
  Btn.CaptionLbl.Cursor := crHand;
  Btn.CaptionLbl.Font.Name := UIFontName;
  Btn.CaptionLbl.Font.Size := AFontSize;
  if ABold then
    Btn.CaptionLbl.Font.Style := [fsBold]
  else
    Btn.CaptionLbl.Font.Style := [];
  Btn.CaptionLbl.OnClick := AOnClick;

  DrawStyledButton(Btn);
end;

function SetProgressTheme(Wnd: HWND; AppName, SubId: String): Integer;
  external 'SetWindowTheme@uxtheme.dll stdcall';
function RoundRegion(X1, Y1, X2, Y2, W, H: Integer): THandle;
  external 'CreateRoundRectRgn@gdi32.dll stdcall';
function ClipProgress(Wnd: HWND; Region: THandle; Redraw: BOOL): Integer;
  external 'SetWindowRgn@user32.dll stdcall';
function FreeRegion(Region: THandle): BOOL;
  external 'DeleteObject@gdi32.dll stdcall';

function PaintProgressNow(Wnd: HWND): BOOL;
  external 'UpdateWindow@user32.dll stdcall';

procedure StyleStoreProgress;
var
  Wnd: HWND;
  Region: THandle;
  H: Integer;
begin
  Wnd := GProgTrack.Handle;
  { Use the Windows progress control with a slim, borderless accent track.
    The default system theme ignores PBM_SETBARCOLOR and forces green. }
  { Non-null, unmatched theme names opt just this control out of theming. }
  SetProgressTheme(Wnd, ' ', ' ');
  SetWindowLongW(Wnd, -16, (GetWindowLongW(Wnd, -16) and not WS_BORDER) or PBS_SMOOTH);
  SetWindowLongW(Wnd, -20, GetWindowLongW(Wnd, -20) and not WS_EX_EDGES);
  SendMessage(Wnd, PBM_SETBARCOLOR, 0, CLR_ACCENT);
  SendMessage(Wnd, PBM_SETBKCOLOR, 0, CLR_DIVIDER_DRW);
  H := GProgTrack.Height;
  Region := RoundRegion(0, 0, GProgTrack.Width + 1, H + 1, H, H);
  if Region <> 0 then
    if ClipProgress(Wnd, Region, False) = 0 then FreeRegion(Region);
end;

procedure DrawFluentCheckmark(Img: TBitmapImage; SizePx: Integer);
var
  P1X, P1Y, P2X, P2Y, P3X, P3Y: Integer;
begin
  Img.Bitmap.Width := SizePx;
  Img.Bitmap.Height := SizePx;
  with Img.Bitmap.Canvas do
  begin
    Brush.Style := bsSolid;
    Brush.Color := CLR_WHITE;
    FillRect(MakeRect(0, 0, SizePx, SizePx));

    Brush.Color := CLR_SUCCESS;
    Pen.Color := CLR_SUCCESS;
    Pen.Width := 1;
    Ellipse(0, 0, SizePx, SizePx);

    Pen.Color := CLR_WHITE;
    Pen.Width := ScaleX(2);
    if Pen.Width < 2 then Pen.Width := 2;
    P1X := (SizePx * 28) div 100;
    P1Y := (SizePx * 52) div 100;
    P2X := (SizePx * 44) div 100;
    P2Y := (SizePx * 68) div 100;
    P3X := (SizePx * 74) div 100;
    P3Y := (SizePx * 34) div 100;
    MoveTo(P1X, P1Y);
    LineTo(P2X, P2Y);
    LineTo(P3X, P3Y);
  end;
end;

function LoadAppIcon(hInst: THandle; Filename: String; Kind: Cardinal;
  Width, Height: Integer; Flags: Cardinal): THandle;
  external 'LoadImageW@user32.dll stdcall';
function DestroyIcon(Icon: THandle): BOOL;
  external 'DestroyIcon@user32.dll stdcall';

procedure LoadInstallerIcon(Img: TBitmapImage; SizePx: Integer);
var
  Icon: THandle;
begin
  ExtractTemporaryFile('app_icon.ico');
  Img.Bitmap.Width := SizePx;
  Img.Bitmap.Height := SizePx;
  Img.Bitmap.Canvas.Brush.Color := CLR_WHITE;
  Img.Bitmap.Canvas.FillRect(MakeRect(0, 0, SizePx, SizePx));
  Icon := LoadAppIcon(0, ExpandConstant('{tmp}\app_icon.ico'), IMAGE_ICON,
    SizePx, SizePx, $0010); { LR_LOADFROMFILE }
  if Icon <> 0 then
  try
    DrawIconEx(Img.Bitmap.Canvas.Handle, 0, 0, Icon, SizePx, SizePx, 0, 0, DI_NORMAL);
  finally
    DestroyIcon(Icon);
  end;
end;

procedure UpdateSummary;
begin
  if GSummaryLbl <> nil then
    GSummaryLbl.Caption := FormatScopeSummary;
end;

procedure SetWindowHeightPx(TargetLogicalH: Integer);
begin
  WizardForm.ClientWidth := ScaleX(WIN_W);
  WizardForm.ClientHeight := ScaleY(TargetLogicalH);
end;

procedure StopAnimation;
begin
  if GAnimating then StopTimer(WizardForm.Handle, 41);
  GAnimating := False;
end;

procedure LayoutOptions(Height: Integer);
var
  Extra: Integer;
begin
  Extra := Height - ScaleY(WIN_H_COMPACT);
  if Extra > 0 then GDrawerPanel.Height := Extra - 1
  else GDrawerPanel.Height := 0;
  GStartBottomLine.Top := Height - ScaleY(BOTTOMBAR_H);
  GStartBottomBar.Top := GStartBottomLine.Top + 1;
  WizardForm.ClientHeight := Height;
end;

procedure AnimateFrame;
var
  Elapsed: Cardinal;
  Inv: Extended;
begin
  Elapsed := GetTickCount - GAnimationStart;
  if Elapsed >= 180 then
  begin
    StopAnimation;
    LayoutOptions(GToHeight);
    GDrawerPanel.Visible := GExpanded;
    GDrawerLine.Visible := GExpanded;
    Exit;
  end;
  Inv := 1.0 - Elapsed / 180.0;
  LayoutOptions(GToHeight - Round((GToHeight - GFromHeight) * Inv * Inv * Inv * Inv));
end;

procedure UpdateDrawerToggle;
begin
  if GExpanded then
  begin
    GToggleLbl.Caption := CustomMessage('VeneraHideOptions');
    GToggleArrow.Caption := #$E70E;
  end
  else
  begin
    GToggleLbl.Caption := CustomMessage('VeneraCustomOptions');
    GToggleArrow.Caption := #$E70D;
  end;
  GToggleBtn.Caption := GToggleLbl.Caption;
end;

procedure SetDrawerVisible(Expand: Boolean);
begin
  StopAnimation;
  GExpanded := Expand and (GCurrentState = UI_STATE_READY);
  if GExpanded then
  begin
    GDrawerLine.Visible := True;
    GDrawerPanel.Visible := True;
    GToHeight := ScaleY(WIN_H_EXPANDED);
  end
  else
  begin
    GToHeight := ScaleY(WIN_H_COMPACT);
  end;
  UpdateDrawerToggle;
  GFromHeight := WizardForm.ClientHeight;
  if GMotion and (GFromHeight <> GToHeight) and WizardForm.Showing and
     (GCurrentState = UI_STATE_READY) then
  begin
    GAnimationStart := GetTickCount;
    GAnimating := StartTimer(WizardForm.Handle, 41, 12, 0) <> 0;
  end;
  if not GAnimating then
  begin
    LayoutOptions(GToHeight);
    GDrawerLine.Visible := GExpanded;
    GDrawerPanel.Visible := GExpanded;
  end;
end;

procedure ApplyState(State: Integer);
var
  IsReady, IsProg, IsDone: Boolean;
begin
  GCurrentState := State;
  IsReady := State = UI_STATE_READY;
  IsProg := State = UI_STATE_PROGRESS;
  IsDone := State = UI_STATE_DONE;

  if not IsReady then
    SetDrawerVisible(False)
  else
  begin
    StopAnimation;
    GExpanded := False;
    LayoutOptions(ScaleY(WIN_H_COMPACT));
  end;

  { State 01 / 02 }
  GMainInstallBtn.Control.Visible := IsReady;
  GSummaryLbl.Visible := IsReady;
  GStartBottomLine.Visible := IsReady;
  GStartBottomBar.Visible := IsReady;
  GDrawerLine.Visible := IsReady and GExpanded;
  GDrawerPanel.Visible := IsReady and GExpanded;

  { State 03 }
  GProgStatusLbl.Visible := IsProg;
  GProgPercentLbl.Visible := IsProg;
  GProgFileLbl.Visible := IsProg;
  GProgBottomLine.Visible := IsProg;
  GProgBottomBar.Visible := IsProg;
  if IsProg and not GProgTrack.Visible then
  begin
    StyleStoreProgress;
    GProgTrack.Visible := True;
    PaintProgressNow(GProgTrack.Handle);
  end
  else if not IsProg then GProgTrack.Visible := False;

  { State 04 }
  GDoneRow.Visible := IsDone;
  GLaunchBtn.Control.Visible := IsDone;
  GDoneCloseBtn.Control.Visible := IsDone;
  GDoneBottomLine.Visible := IsDone;
  GDoneBottomBar.Visible := IsDone;

  if IsDone then
    GDonePathLbl.Caption := FmtMessage(CustomMessage('VeneraInstalledTo'), [CompactPathText(WizardDirValue, 58)]);
end;

procedure FinishClose; forward;
procedure EndFadeIn;
begin
  if not GMotion then Exit;
  SetOpacity(WizardForm.Handle, 0, 255, 2);
  SetWindowLongW(WizardForm.Handle, -20, GetWindowLongW(WizardForm.Handle, -20) and $FFF7FFFF);
  WizardForm.Repaint;
end;

procedure StartFade(Closing: Boolean);
begin
  if GFadeOut then Exit;
  GFadeStart := GetTickCount;
  GFadeOut := Closing;
  GFadeIn := not Closing;
  if GMotion then
  begin
    SetWindowLongW(WizardForm.Handle, -20, GetWindowLongW(WizardForm.Handle, -20) or $80000);
    if Closing then SetOpacity(WizardForm.Handle, 0, 255, 2)
    else SetOpacity(WizardForm.Handle, 0, 0, 2);
    if StartTimer(WizardForm.Handle, 42, 12, 0) <> 0 then Exit;
  end;
  GFadeIn := False;
  GFadeOut := False;
  if Closing then FinishClose
  else EndFadeIn;
end;

procedure FadeFrame;
var
  Fraction: Extended;
  Alpha: Integer;
begin
  Fraction := (GetTickCount - GFadeStart) / 160.0;
  if Fraction >= 1 then
  begin
    StopTimer(WizardForm.Handle, 42);
    GFadeIn := False;
    if GFadeOut then FinishClose
    else EndFadeIn;
    Exit;
  end;
  if GFadeOut then Alpha := Round(255 * (1 - Fraction * Fraction))
  else Alpha := Round(255 * Fraction * (2 - Fraction));
  SetOpacity(WizardForm.Handle, 0, Alpha, 2);
end;

procedure ForceCloseSetup;
begin
  if WizardSilent or not WizardForm.Showing or not GMotion then FinishClose
  else StartFade(True);
end;

function CursorPosition(var Pt: TPoint): Integer;
  external 'GetCursorPos@user32.dll stdcall';
function PointToClient(Wnd: HWND; var Pt: TPoint): Integer;
  external 'ScreenToClient@user32.dll stdcall';
function ForegroundWindow: HWND;
  external 'GetForegroundWindow@user32.dll stdcall';
function MouseKeyState(Key: Integer): SmallInt;
  external 'GetKeyState@user32.dll stdcall';

{ The bitmap and its caption share one hit area. Inno does not expose
  mouse enter/leave on these controls. Redraw only on state changes. }
function PointerOver(C: TControl; ScreenPt: TPoint): Boolean;
var
  Pt: TPoint;
begin
  Pt := ScreenPt;
  Result := C.Visible and C.Enabled and C.Parent.Visible and
    (PointToClient(C.Parent.Handle, Pt) <> 0) and
    (Pt.X >= C.Left) and (Pt.X < C.Left + C.Width) and
    (Pt.Y >= C.Top) and (Pt.Y < C.Top + C.Height);
end;

procedure TrackButton(var Btn: TStyledButton; Pt: TPoint; Active, Down: Boolean);
var
  Hot, Focused: Boolean;
begin
  Hot := Active and PointerOver(Btn.Control, Pt);
  Focused := Active and (WizardForm.ActiveControl = Btn.Control);
  if (Focused <> Btn.Focused) or (Hot <> Btn.Hovered) or ((Hot and Down) <> Btn.Pressed) then
  begin
    Btn.Focused := Focused;
    Btn.Hovered := Hot;
    Btn.Pressed := Hot and Down;
    DrawStyledButton(Btn);
  end;
end;

procedure TrackLink(Lbl: TLabel; Hot: Boolean; Normal, Highlight: TColor);
begin
  if Hot = (fsUnderline in Lbl.Font.Style) then Exit;
  if Hot then
  begin
    Lbl.Font.Style := [fsUnderline];
    Lbl.Font.Color := Highlight;
  end else
  begin
    Lbl.Font.Style := [];
    Lbl.Font.Color := Normal;
  end;
end;

procedure UpdatePointerFeedback;
var
  Pt: TPoint;
  Active, Down: Boolean;
begin
  if not WizardForm.Visible or (GDoneCloseBtn.Bg = nil) then Exit;
  Active := (ForegroundWindow = WizardForm.Handle) and (CursorPosition(Pt) <> 0);
  Down := Active and (MouseKeyState(1) < 0);
  TrackButton(GMainInstallBtn, Pt, Active, Down);
  TrackButton(GBrowseBtn, Pt, Active, Down);
  TrackButton(GCancelBtn, Pt, Active, Down);
  TrackButton(GLaunchBtn, Pt, Active, Down);
  TrackButton(GDoneCloseBtn, Pt, Active, Down);
  TrackLink(GToggleLbl, Active and ((WizardForm.ActiveControl = GToggleBtn) or
    PointerOver(GToggleBtn, Pt)), CLR_ACCENT, CLR_ACCENT_HOVER);
  GToggleArrow.Font.Color := GToggleLbl.Font.Color;
end;

function CustomWndProc(hWnd: HWND; Msg: Cardinal; wParam, lParam: LongWord): Longint;
begin
  if (Msg = $0113) and (wParam = 46) then
  begin
    UpdatePointerFeedback;
    Result := 0;
    Exit;
  end;
  if (Msg = $0113) and (wParam = 42) and (GFadeOut or GFadeIn) then
  begin
    FadeFrame;
    Result := 0;
    Exit;
  end;
  if (Msg = $0010) and GSurface.Visible and GOpened and not GSkipCloseConfirm and
     (GCurrentState <> UI_STATE_PROGRESS) and WizardForm.Showing and
     not WizardSilent then
  begin
    ForceCloseSetup;
    Result := 0;
    Exit;
  end;
  if (Msg = $0113) and (wParam = 41) and GAnimating then
  begin
    AnimateFrame;
    Result := 0;
    Exit;
  end;
  Result := CallWindowProcW(GOldWndProc, hWnd, Msg, wParam, lParam);
end;

procedure FinishClose;
begin
  GSkipCloseConfirm := True;
  if GCurrentState = UI_STATE_DONE then
  begin
    if WizardForm.NextButton <> nil then
    begin
      WizardForm.NextButton.Enabled := True;
      if WizardForm.NextButton.OnClick <> nil then
        WizardForm.NextButton.OnClick(WizardForm.NextButton);
    end;
  end
  else
  begin
    if WizardForm.CancelButton <> nil then
    begin
      WizardForm.CancelButton.Enabled := True;
      if WizardForm.CancelButton.OnClick <> nil then
        WizardForm.CancelButton.OnClick(WizardForm.CancelButton);
    end;
  end;
end;

procedure DoneCloseClick(Sender: TObject);
begin
  ForceCloseSetup;
end;

procedure ToggleDrawerClick(Sender: TObject);
begin
  SetDrawerVisible(not GExpanded);
end;

procedure DirEditChange(Sender: TObject);
begin
  UpdateSummary;
end;

procedure BrowseBtnClick(Sender: TObject);
var
  SelectedDir: String;
begin
  SelectedDir := GDirEdit.Text;
  if BrowseForFolder(CustomMessage('VeneraBrowseTitle'), SelectedDir, True) then
    GDirEdit.Text := SelectedDir;
end;

procedure InstallBtnClick(Sender: TObject);
begin
  WizardForm.NextButton.OnClick(WizardForm.NextButton);
end;

procedure CancelInstallClick(Sender: TObject);
begin
  WizardForm.CancelButton.OnClick(WizardForm.CancelButton);
end;

procedure LaunchBtnClick(Sender: TObject);
begin
  if WizardForm.RunList.Items.Count > 0 then
    WizardForm.RunList.Checked[0] := True;
  ForceCloseSetup;
end;

procedure EnsureWindowHooks;
begin
  ApplyWin11Corners;
  if WizardForm.Handle <> GHookedHandle then
  begin
    if (GHookedHandle <> 0) and (GOldWndProc <> 0) then
      SetWindowLongW(GHookedHandle, GWL_WNDPROC, GOldWndProc);
    if GCallbackAddr = 0 then
      GCallbackAddr := CreateCallback(@CustomWndProc);
    GHookedHandle := WizardForm.Handle;
    GOldWndProc := SetWindowLongW(GHookedHandle, GWL_WNDPROC, GCallbackAddr);
    if not WizardSilent then StartTimer(GHookedHandle, 46, 32, 0);
  end;
end;

procedure WizardFormActivate(Sender: TObject);
begin
  EnsureWindowHooks;
  if not GOpened and not WizardSilent then
  begin
    GOpened := True;
    if GSurface.Visible and (GCurrentState = UI_STATE_READY) then
      WizardForm.ActiveControl := GMainInstallBtn.Control;
    StartFade(False);
  end;
end;

procedure BuildCustomUI;
var
  ToggleFace: TPanel;
begin
  GNativeWidth := WizardForm.ClientWidth;
  GNativeHeight := WizardForm.ClientHeight;
  GSurface := TPanel.Create(WizardForm);
  GSurface.Parent := WizardForm;
  GSurface.Align := alClient;
  GSurface.BevelOuter := bvNone;
  GSurface.ParentBackground := False;
  GSurface.Color := CLR_WHITE;
  WizardForm.Constraints.MinWidth := 0;
  WizardForm.Constraints.MinHeight := 0;
  WizardForm.BorderStyle := bsSingle;
  WizardForm.BorderIcons := [biSystemMenu, biMinimize];
  WizardForm.Color := CLR_WHITE;
  WizardForm.Font.Name := UIFontName;
  WizardForm.Caption := CustomMessage('VeneraSetupTitle');
  SetWindowHeightPx(WIN_H_COMPACT);
  ApplyWin11Corners;

  GHeaderIcon := TBitmapImage.Create(WizardForm);
  GHeaderIcon.Parent := GSurface;
  GHeaderIcon.Left := ScaleX((WIN_W - 64) div 2);
  GHeaderIcon.Top := ScaleY(36);
  GHeaderIcon.Width := ScaleX(64);
  GHeaderIcon.Height := ScaleY(64);
  GHeaderIcon.Stretch := False;
  LoadInstallerIcon(GHeaderIcon, ScaleX(64));

  GHeaderName := TLabel.Create(WizardForm);
  GHeaderName.Parent := GSurface;
  GHeaderName.Left := ScaleX(20);
  GHeaderName.Top := ScaleY(104);
  GHeaderName.Width := ScaleX(WIN_W - 40);
  GHeaderName.Height := ScaleY(28);
  GHeaderName.AutoSize := False;
  GHeaderName.Alignment := taCenter;
  GHeaderName.Caption := '{#MyAppName}';
  GHeaderName.Font.Name := UIFontName;
  GHeaderName.Font.Size := 15;
  GHeaderName.Font.Style := [fsBold];
  GHeaderName.Font.Color := CLR_TEXT_MAIN;

  GHeaderMeta := TLabel.Create(WizardForm);
  GHeaderMeta.Parent := GSurface;
  GHeaderMeta.Left := ScaleX(20);
  GHeaderMeta.Top := ScaleY(134);
  GHeaderMeta.Width := ScaleX(WIN_W - 40);
  GHeaderMeta.Height := ScaleY(18);
  GHeaderMeta.AutoSize := False;
  GHeaderMeta.Alignment := taCenter;
  GHeaderMeta.Caption := 'v{#MyAppVersion} · {#MyArchLabel}';
  GHeaderMeta.Font.Name := UIFontName;
  GHeaderMeta.Font.Size := 9;
  GHeaderMeta.Font.Color := CLR_TEXT_MUTED;

  GHeaderTagline := TLabel.Create(WizardForm);
  GHeaderTagline.Parent := GSurface;
  GHeaderTagline.Left := ScaleX(20);
  GHeaderTagline.Top := ScaleY(156);
  GHeaderTagline.Width := ScaleX(WIN_W - 40);
  GHeaderTagline.Height := ScaleY(20);
  GHeaderTagline.AutoSize := False;
  GHeaderTagline.Alignment := taCenter;
  GHeaderTagline.Caption := CustomMessage('VeneraAppTagline');
  GHeaderTagline.Font.Name := UIFontName;
  GHeaderTagline.Font.Size := 9;
  GHeaderTagline.Font.Color := CLR_TEXT_SUB;

  { ---------- State 01: Compact landing ---------- }
  CreateStyledButton(GMainInstallBtn, GSurface,
    ScaleX((WIN_W - 192) div 2), ScaleY(196), ScaleX(192), ScaleY(38),
    CustomMessage('VeneraInstallNow'), bsPrimary, 10, True, @InstallBtnClick);

  GSummaryLbl := TLabel.Create(WizardForm);
  GSummaryLbl.Parent := GSurface;
  GSummaryLbl.Left := ScaleX(20);
  GSummaryLbl.Top := ScaleY(246);
  GSummaryLbl.Width := ScaleX(WIN_W - 40);
  GSummaryLbl.Height := ScaleY(18);
  GSummaryLbl.AutoSize := False;
  GSummaryLbl.Alignment := taCenter;
  GSummaryLbl.ShowAccelChar := False;
  GSummaryLbl.Font.Name := UIFontName;
  GSummaryLbl.Font.Size := 8;
  GSummaryLbl.Font.Color := CLR_TEXT_MUTED;

  GStartBottomLine := TPanel.Create(WizardForm);
  GStartBottomLine.Parent := GSurface;
  GStartBottomLine.Left := 0;
  GStartBottomLine.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H);
  GStartBottomLine.Width := ScaleX(WIN_W);
  GStartBottomLine.Height := 1;
  GStartBottomLine.BevelOuter := bvNone;
  GStartBottomLine.Color := CLR_DIVIDER_DRW;
  GStartBottomLine.ParentBackground := False;

  GStartBottomBar := TPanel.Create(WizardForm);
  GStartBottomBar.Parent := GSurface;
  GStartBottomBar.Left := 0;
  GStartBottomBar.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H) + 1;
  GStartBottomBar.Width := ScaleX(WIN_W);
  GStartBottomBar.Height := ScaleY(BOTTOMBAR_H) - 1;
  GStartBottomBar.BevelOuter := bvNone;
  GStartBottomBar.Color := CLR_SURFACE_ALT;
  GStartBottomBar.ParentBackground := False;

  ToggleFace := ButtonFace(GToggleBtn, GStartBottomBar, ScaleX(WIN_W - 150), 0,
    ScaleX(136), GStartBottomBar.Height, CustomMessage('VeneraCustomOptions'), @ToggleDrawerClick);
  GToggleLbl := TLabel.Create(WizardForm);
  GToggleLbl.Parent := ToggleFace;
  GToggleLbl.Top := 0;
  GToggleLbl.Width := ScaleX(112);
  GToggleLbl.Height := GStartBottomBar.Height;
  GToggleLbl.AutoSize := False;
  GToggleLbl.Alignment := taRightJustify;
  GToggleLbl.Layout := tlCenter;
  GToggleLbl.Transparent := True;
  GToggleLbl.Cursor := crHand;
  GToggleLbl.Font.Name := UIFontName;
  GToggleLbl.Font.Size := 10;
  GToggleLbl.Font.Color := CLR_ACCENT;
  GToggleLbl.OnClick := @ToggleDrawerClick;
  GToggleArrow := TLabel.Create(WizardForm);
  GToggleArrow.Parent := ToggleFace;
  GToggleArrow.AutoSize := False;
  GToggleArrow.Left := GToggleLbl.Left + GToggleLbl.Width;
  GToggleArrow.Top := 0;
  GToggleArrow.Width := ScaleX(24);
  GToggleArrow.Height := GStartBottomBar.Height;
  GToggleArrow.Alignment := taCenter;
  GToggleArrow.Layout := tlCenter;
  GToggleArrow.Transparent := True;
  GToggleArrow.Cursor := crHand;
  GToggleArrow.Font.Name := 'Segoe MDL2 Assets';
  GToggleArrow.Font.Size := 10;
  GToggleArrow.Font.Color := CLR_ACCENT;
  GToggleArrow.OnClick := @ToggleDrawerClick;
  UpdateDrawerToggle;

  { ---------- State 02: Expanded bottom drawer ---------- }
  GDrawerLine := TPanel.Create(WizardForm);
  GDrawerLine.Parent := GSurface;
  GDrawerLine.Left := 0;
  GDrawerLine.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H);
  GDrawerLine.Width := ScaleX(WIN_W);
  GDrawerLine.Height := 1;
  GDrawerLine.BevelOuter := bvNone;
  GDrawerLine.Color := CLR_DIVIDER_DRW;
  GDrawerLine.ParentBackground := False;
  GDrawerLine.Visible := False;

  GDrawerPanel := TPanel.Create(WizardForm);
  GDrawerPanel.Parent := GSurface;
  GDrawerPanel.Left := 0;
  GDrawerPanel.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H) + 1;
  GDrawerPanel.Width := ScaleX(WIN_W);
  GDrawerPanel.Height := 0;
  GDrawerPanel.BevelOuter := bvNone;
  GDrawerPanel.Color := CLR_SURFACE_ALT;
  GDrawerPanel.ParentBackground := False;
  GDrawerPanel.Visible := False;

  GLocLabel := TLabel.Create(WizardForm);
  GLocLabel.Parent := GDrawerPanel;
  GLocLabel.Left := ScaleX(24);
  GLocLabel.Top := ScaleY(16);
  GLocLabel.Width := ScaleX(76);
  GLocLabel.Height := ScaleY(32);
  GLocLabel.AutoSize := False;
  GLocLabel.Layout := tlCenter;
  GLocLabel.Caption := CustomMessage('VeneraLabelLocation');
  GLocLabel.Font.Name := UIFontName;
  GLocLabel.Font.Size := 9;
  GLocLabel.Font.Color := CLR_TEXT_SUB;

  GDirEdit := WizardForm.DirEdit;
  GDirEdit.Parent := GDrawerPanel;
  GDirEdit.Left := ScaleX(106);
  GDirEdit.Width := ScaleX(246);
  GDirEdit.Font.Name := UIFontName;
  GDirEdit.Font.Size := 9;
  GDirEdit.Top := ScaleY(32) - GDirEdit.Height div 2;
  GDirEdit.OnChange := @DirEditChange;
  SendMessage(GDirEdit.Handle, $00D3, 3, ScaleX(6) + (ScaleX(6) shl 16));

  CreateStyledButton(GBrowseBtn, GDrawerPanel,
    ScaleX(360), ScaleY(16), ScaleX(76), ScaleY(32),
    CustomMessage('VeneraBrowseBtn'), bsSecondary, 9, False, @BrowseBtnClick);

  GShortcutLabel := TLabel.Create(WizardForm);
  GShortcutLabel.Parent := GDrawerPanel;
  GShortcutLabel.Left := ScaleX(24);
  GShortcutLabel.Top := ScaleY(60);
  GShortcutLabel.Width := ScaleX(76);
  GShortcutLabel.Height := ScaleY(24);
  GShortcutLabel.AutoSize := False;
  GShortcutLabel.Layout := tlCenter;
  GShortcutLabel.Caption := CustomMessage('VeneraLabelShortcuts');
  GShortcutLabel.Font.Name := UIFontName;
  GShortcutLabel.Font.Size := 9;
  GShortcutLabel.Font.Color := CLR_TEXT_SUB;

  GDesktopCheck := TNewCheckBox.Create(WizardForm);
  GDesktopCheck.Parent := GDrawerPanel;
  GDesktopCheck.Left := ScaleX(106);
  GDesktopCheck.Top := ScaleY(60);
  if GLangIsZh then GDesktopCheck.Width := ScaleX(142)
  else GDesktopCheck.Width := ScaleX(134);
  GDesktopCheck.Height := ScaleY(24);
  GDesktopCheck.Caption := CustomMessage('VeneraCreateDesktopShortcut');
  GDesktopCheck.Font.Name := UIFontName;
  GDesktopCheck.Font.Size := 9;
  GDesktopCheck.Color := CLR_SURFACE_ALT;

  GStartMenuCheck := TNewCheckBox.Create(WizardForm);
  GStartMenuCheck.Parent := GDrawerPanel;
  GStartMenuCheck.Left := GDesktopCheck.Left + GDesktopCheck.Width + ScaleX(6);
  GStartMenuCheck.Top := ScaleY(60);
  GStartMenuCheck.Width := ScaleX(WIN_W - 24) - GStartMenuCheck.Left;
  GStartMenuCheck.Height := ScaleY(24);
  GStartMenuCheck.Caption := CustomMessage('VeneraCreateStartMenuShortcut');
  GStartMenuCheck.Font.Name := UIFontName;
  GStartMenuCheck.Font.Size := 9;
  GStartMenuCheck.Color := CLR_SURFACE_ALT;

  { ---------- State 03: Installing progress ---------- }
  GProgStatusLbl := TLabel.Create(WizardForm);
  GProgStatusLbl.Parent := GSurface;
  GProgStatusLbl.Left := ScaleX(28);
  GProgStatusLbl.Top := ScaleY(204);
  GProgStatusLbl.Width := ScaleX(332);
  GProgStatusLbl.Height := ScaleY(20);
  GProgStatusLbl.AutoSize := False;
  GProgStatusLbl.Caption := CustomMessage('VeneraInstallingTitle');
  GProgStatusLbl.Font.Name := UIFontName;
  GProgStatusLbl.Font.Size := 9;
  GProgStatusLbl.Font.Color := CLR_TEXT_MAIN;
  GProgStatusLbl.Visible := False;

  GProgPercentLbl := TLabel.Create(WizardForm);
  GProgPercentLbl.Parent := GSurface;
  GProgPercentLbl.Left := ScaleX(364);
  GProgPercentLbl.Top := ScaleY(204);
  GProgPercentLbl.Width := ScaleX(68);
  GProgPercentLbl.Height := ScaleY(20);
  GProgPercentLbl.AutoSize := False;
  GProgPercentLbl.Alignment := taRightJustify;
  GProgPercentLbl.Caption := '0%';
  GProgPercentLbl.Font.Name := UIFontName;
  GProgPercentLbl.Font.Size := 9;
  GProgPercentLbl.Font.Style := [fsBold];
  GProgPercentLbl.Font.Color := CLR_ACCENT;
  GProgPercentLbl.Visible := False;

  GProgTrack := WizardForm.ProgressGauge;
  GProgTrack.Visible := False;
  GProgTrack.Parent := GSurface;
  GProgTrack.Left := ScaleX(28);
  GProgTrack.Top := ScaleY(232);
  GProgTrack.Width := ScaleX(WIN_W - 56);
  GProgTrack.Height := ScaleY(4);

  GProgFileLbl := TLabel.Create(WizardForm);
  GProgFileLbl.Parent := GSurface;
  GProgFileLbl.Left := ScaleX(28);
  GProgFileLbl.Top := ScaleY(244);
  GProgFileLbl.Width := ScaleX(WIN_W - 56);
  GProgFileLbl.Height := ScaleY(18);
  GProgFileLbl.AutoSize := False;
  GProgFileLbl.ShowAccelChar := False;
  GProgFileLbl.Caption := '';
  GProgFileLbl.Font.Name := UIFontName;
  GProgFileLbl.Font.Size := 8;
  GProgFileLbl.Font.Color := CLR_TEXT_MUTED;
  GProgFileLbl.Visible := False;

  GProgBottomLine := TPanel.Create(WizardForm);
  GProgBottomLine.Parent := GSurface;
  GProgBottomLine.Left := 0;
  GProgBottomLine.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H);
  GProgBottomLine.Width := ScaleX(WIN_W);
  GProgBottomLine.Height := 1;
  GProgBottomLine.BevelOuter := bvNone;
  GProgBottomLine.Color := CLR_DIVIDER_DRW;
  GProgBottomLine.ParentBackground := False;
  GProgBottomLine.Visible := False;

  GProgBottomBar := TPanel.Create(WizardForm);
  GProgBottomBar.Parent := GSurface;
  GProgBottomBar.Left := 0;
  GProgBottomBar.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H) + 1;
  GProgBottomBar.Width := ScaleX(WIN_W);
  GProgBottomBar.Height := ScaleY(BOTTOMBAR_H) - 1;
  GProgBottomBar.BevelOuter := bvNone;
  GProgBottomBar.Color := CLR_SURFACE_ALT;
  GProgBottomBar.ParentBackground := False;
  GProgBottomBar.Visible := False;

  GProgTipLbl := TLabel.Create(WizardForm);
  GProgTipLbl.Parent := GProgBottomBar;
  GProgTipLbl.Left := ScaleX(18);
  GProgTipLbl.Top := 0;
  GProgTipLbl.Width := ScaleX(328);
  GProgTipLbl.Height := GProgBottomBar.Height;
  GProgTipLbl.AutoSize := False;
  GProgTipLbl.Layout := tlCenter;
  GProgTipLbl.Transparent := True;
  GProgTipLbl.Caption := CustomMessage('VeneraUpgradeTip');
  GProgTipLbl.Font.Name := UIFontName;
  GProgTipLbl.Font.Size := 8;
  GProgTipLbl.Font.Color := CLR_TEXT_MUTED;

  CreateStyledButton(GCancelBtn, GProgBottomBar,
    ScaleX(WIN_W - 96), ScaleY(6), ScaleX(78), ScaleY(31),
    CustomMessage('VeneraCancelBtn'), bsSecondary, 9, False, @CancelInstallClick);

  { ---------- State 04: Finished ---------- }
  GDoneRow := TPanel.Create(WizardForm);
  GDoneRow.Parent := GSurface;
  GDoneRow.Top := ScaleY(194);
  GDoneRow.Height := ScaleY(24);
  GDoneRow.BevelOuter := bvNone;
  GDoneRow.Color := CLR_WHITE;
  GDoneRow.ParentBackground := False;
  GDoneRow.Visible := False;

  GDoneCheck := TBitmapImage.Create(WizardForm);
  GDoneCheck.Parent := GDoneRow;
  GDoneCheck.Left := ScaleX(8);
  GDoneCheck.Top := 0;
  GDoneCheck.Width := ScaleX(24);
  GDoneCheck.Height := ScaleY(24);
  GDoneCheck.Stretch := False;
  DrawFluentCheckmark(GDoneCheck, ScaleX(24));

  GDoneLbl := TLabel.Create(WizardForm);
  GDoneLbl.Parent := GDoneRow;
  GDoneLbl.Left := ScaleX(36);
  GDoneLbl.AutoSize := True;
  GDoneLbl.Layout := tlCenter;
  GDoneLbl.Caption := CustomMessage('VeneraReadyTitle');
  GDoneLbl.ShowAccelChar := False;
  GDoneLbl.Font.Name := UIFontName;
  GDoneLbl.Font.Size := 10;
  GDoneLbl.Font.Style := [fsBold];
  GDoneLbl.Font.Color := CLR_TEXT_MAIN;
  GDoneLbl.Top := (GDoneRow.Height - GDoneLbl.Height) div 2;
  GDoneRow.Width := GDoneLbl.Left + GDoneLbl.Width + ScaleX(8);
  GDoneRow.Left := (ScaleX(WIN_W) - GDoneRow.Width) div 2;

  CreateStyledButton(GLaunchBtn, GSurface,
    ScaleX((WIN_W - 156 - 12 - 86) div 2), ScaleY(232), ScaleX(156), ScaleY(36),
    CustomMessage('VeneraLaunchApp'), bsPrimary, 9, True, @LaunchBtnClick);
  GLaunchBtn.Control.Visible := False;

  CreateStyledButton(GDoneCloseBtn, GSurface,
    ScaleX((WIN_W - 156 - 12 - 86) div 2 + 156 + 12), ScaleY(232), ScaleX(86), ScaleY(36),
    CustomMessage('VeneraCloseBtn'), bsSecondary, 9, False, @DoneCloseClick);
  GDoneCloseBtn.Control.Visible := False;

  GDoneBottomLine := TPanel.Create(WizardForm);
  GDoneBottomLine.Parent := GSurface;
  GDoneBottomLine.Left := 0;
  GDoneBottomLine.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H);
  GDoneBottomLine.Width := ScaleX(WIN_W);
  GDoneBottomLine.Height := 1;
  GDoneBottomLine.BevelOuter := bvNone;
  GDoneBottomLine.Color := CLR_DIVIDER_DRW;
  GDoneBottomLine.ParentBackground := False;
  GDoneBottomLine.Visible := False;

  GDoneBottomBar := TPanel.Create(WizardForm);
  GDoneBottomBar.Parent := GSurface;
  GDoneBottomBar.Left := 0;
  GDoneBottomBar.Top := ScaleY(WIN_H_COMPACT - BOTTOMBAR_H) + 1;
  GDoneBottomBar.Width := ScaleX(WIN_W);
  GDoneBottomBar.Height := ScaleY(BOTTOMBAR_H) - 1;
  GDoneBottomBar.BevelOuter := bvNone;
  GDoneBottomBar.Color := CLR_SURFACE_ALT;
  GDoneBottomBar.ParentBackground := False;
  GDoneBottomBar.Visible := False;

  GDonePathLbl := TLabel.Create(WizardForm);
  GDonePathLbl.Parent := GDoneBottomBar;
  GDonePathLbl.Left := ScaleX(18);
  GDonePathLbl.Top := 0;
  GDonePathLbl.Width := ScaleX(WIN_W - 36);
  GDonePathLbl.Height := GDoneBottomBar.Height;
  GDonePathLbl.AutoSize := False;
  GDonePathLbl.Layout := tlCenter;
  GDonePathLbl.Transparent := True;
  GDonePathLbl.ShowAccelChar := False;
  GDonePathLbl.Font.Name := UIFontName;
  GDonePathLbl.Font.Size := 8;
  GDonePathLbl.Font.Color := CLR_TEXT_MUTED;

  WizardForm.OnActivate := @WizardFormActivate;
end;

procedure ShortcutChanged(Sender: TObject);
begin
  if Sender = GDesktopCheck then GDesktopChanged := True
  else GStartMenuChanged := True;
end;

procedure InitializeWizard;
var
  Effects, I: Integer;
  Deselected, Arg: String;
begin
  Effects := 1;
  GetAnimationSetting($1042, 0, Effects, 0);
  GMotion := (Effects <> 0) and not WizardSilent;
  GLangIsZh := ActiveLanguage = 'chinesesimplified';
  if WizardSilent then Exit;
  BuildCustomUI;
  { Inno resolves command-line and INF overrides only when entering
    wpSelectTasks. Let that page show the final choices in this case. }
  for I := 1 to ParamCount do
  begin
    Arg := Lowercase(ParamStr(I));
    if (Pos('/tasks=', Arg) = 1) or (Pos('/mergetasks=', Arg) = 1) or
       (Pos('/loadinf=', Arg) = 1) then GNativeTasks := True;
  end;
  if GNativeTasks then
  begin
    GDesktopCheck.Visible := False;
    GStartMenuCheck.Visible := False;
    GShortcutLabel.Width := ScaleX(WIN_W - 48);
    GShortcutLabel.Caption := CustomMessage('VeneraReviewShortcuts');
    GMainInstallBtn.Control.Caption := SetupMessage(msgButtonNext);
    GMainInstallBtn.CaptionLbl.ShowAccelChar := True;
    GMainInstallBtn.CaptionLbl.Caption := GMainInstallBtn.Control.Caption;
  end;
  { The drawer precedes TasksList. Preview Inno's existing preferences,
    including 3.8.1 installations, without storing a second copy. }
  Deselected := '';
  RegQueryStringValue(HKA, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\' +
    ExpandConstant('{#SetupSetting("AppId")}') + '_is1', 'Inno Setup: Deselected Tasks', Deselected);
  Deselected := ',' + Lowercase(Deselected) + ',';
  GDesktopCheck.Checked := Pos(',desktopicon,', Deselected) = 0;
  GStartMenuCheck.Checked := Pos(',startmenuicon,', Deselected) = 0;
  GDesktopCheck.OnClick := @ShortcutChanged;
  GStartMenuCheck.OnClick := @ShortcutChanged;
  ApplyState(UI_STATE_READY);
  WizardForm.Position := poScreenCenter;
  EnsureWindowHooks;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = wpSelectTasks) and not GNativeTasks;
  { Preserve native task defaults, previous selections and command-line
    options unless the user explicitly changed an option in the drawer. }
  if not Result or WizardSilent then Exit;
  if GDesktopChanged then
  begin
    if GDesktopCheck.Checked then WizardSelectTasks('desktopicon')
    else WizardSelectTasks('!desktopicon');
  end;
  if GStartMenuChanged then
  begin
    if GStartMenuCheck.Checked then WizardSelectTasks('startmenuicon')
    else WizardSelectTasks('!startmenuicon');
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if WizardSilent then Exit;
  { Leave files-in-use, restart and any other system prompts to Inno. }
  GSurface.Visible := (CurPageID = wpSelectDir) or (CurPageID = wpInstalling) or
    ((CurPageID = wpFinished) and not WizardForm.YesRadio.Visible);
  WizardForm.OuterNotebook.Visible := not GSurface.Visible;
  WizardForm.NextButton.TabStop := not GSurface.Visible;
  WizardForm.BackButton.TabStop := not GSurface.Visible;
  WizardForm.CancelButton.TabStop := not GSurface.Visible;
  if not GSurface.Visible then
  begin
    StopAnimation;
    WizardForm.ClientWidth := GNativeWidth;
    WizardForm.ClientHeight := GNativeHeight;
    Exit;
  end;
  GSurface.BringToFront;
  SetWindowHeightPx(WIN_H_COMPACT);
  case CurPageID of
    wpSelectDir:
      begin
        UpdateSummary;
        ApplyState(UI_STATE_READY);
      end;
    wpInstalling: ApplyState(UI_STATE_PROGRESS);
    wpFinished:
      begin
        ApplyState(UI_STATE_DONE);
        WizardForm.ActiveControl := GDoneCloseBtn.Control;
      end;
  end;
end;

procedure CurInstallProgressChanged(CurProgress, MaxProgress: Integer);
var
  Pct: Integer;
begin
  if WizardSilent then Exit;
  if MaxProgress > 0 then
    Pct := Trunc((CurProgress * 100.0) / MaxProgress)
  else
    Pct := 0;
  if Pct < 0 then Pct := 0;
  if Pct > 100 then Pct := 100;
  if Pct <= GLastPercent then Exit;
  GLastPercent := Pct;
  if GProgPercentLbl <> nil then
    GProgPercentLbl.Caption := IntToStr(Pct) + '%';
  { Only file/status text is throttled. The percentage follows the gauge. }
  if (Pct < 100) and (GetTickCount - GProgressTick < 80) then Exit;
  GProgressTick := GetTickCount;
  if (GProgFileLbl <> nil) and (WizardForm.FilenameLabel <> nil) then
  begin
    if Trim(WizardForm.FilenameLabel.Caption) <> '' then
      GProgFileLbl.Caption := CompactPathText(
        FmtMessage(CustomMessage('VeneraExtractingPrefix'), [ExtractFileName(WizardForm.FilenameLabel.Caption)]),
        60
      )
    else
      GProgFileLbl.Caption := '';
  end;
  if (GProgStatusLbl <> nil) and (WizardForm.StatusLabel <> nil) then
  begin
    if Trim(WizardForm.StatusLabel.Caption) <> '' then
      GProgStatusLbl.Caption := WizardForm.StatusLabel.Caption
    else
      GProgStatusLbl.Caption := CustomMessage('VeneraInstallingTitle');
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if WizardSilent then Exit;
  if CurStep = ssInstall then
  begin
    if GProgStatusLbl <> nil then
      GProgStatusLbl.Caption := CustomMessage('VeneraInstallingTitle');
  end
  else if CurStep = ssPostInstall then
  begin
    if GProgStatusLbl <> nil then
      GProgStatusLbl.Caption := CustomMessage('VeneraFinishingTitle');
    if GProgPercentLbl <> nil then
      GProgPercentLbl.Caption := '100%';
    GLastPercent := 100;
  end;
end;

procedure CancelButtonClick(CurPageID: Integer; var Cancel, Confirm: Boolean);
begin
  if WizardSilent then Exit;
  if not GSurface.Visible then Exit;
  if GSkipCloseConfirm or (CurPageID <> wpInstalling) then
  begin
    Confirm := False;
    Cancel := True;
  end
  else
  begin
    Confirm := True;
    Cancel := True;
  end;
end;

procedure DeinitializeSetup;
begin
  StopAnimation;
  if GHookedHandle <> 0 then
  begin
    StopTimer(GHookedHandle, 42);
    StopTimer(GHookedHandle, 46);
  end;
  if (GHookedHandle <> 0) and (GOldWndProc <> 0) then
  begin
    SetWindowLongW(GHookedHandle, GWL_WNDPROC, GOldWndProc);
    GHookedHandle := 0;
    GOldWndProc := 0;
  end;
end;
