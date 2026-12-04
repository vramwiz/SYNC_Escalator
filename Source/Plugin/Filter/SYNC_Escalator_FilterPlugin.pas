unit SYNC_Escalator_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// エスカレーター演出の登録と、オブジェクト単位の描画資源を管理する。

interface

uses AviUtl2FilterTypes;

const
  ESCALATOR_REQUIRED_VERSION = 2011600;

// DLL 所有の登録テーブルを返す。ホスト側で解放しない。
function GetEscalatorFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses
  System.SysUtils, System.SyncObjs, Winapi.Windows, PluginFilterTable,
  Escalator_Scene, Escalator_Parameters, Escalator_Renderer;

type
  TEscalatorSession = class
  private
    FLock: TCriticalSection;
    FRenderer: TEscalatorRenderer;
  public
    constructor Create;
    destructor Destroy; override;
    function Draw(Video: PFILTER_PROC_VIDEO; Width, Height: Integer): Byte;
  end;

var
  TableRegistered: Boolean;

constructor TEscalatorSession.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FRenderer := TEscalatorRenderer.Create;
end;

destructor TEscalatorSession.Destroy;
begin
  FRenderer.Free;
  FLock.Free;
  inherited;
end;

function TEscalatorSession.Draw(Video: PFILTER_PROC_VIDEO; Width, Height: Integer): Byte;
var
  Settings: TSceneSettings;
  Clock: Double;
  Running: Boolean;
  Pixels: PPIXEL_RGBA;
begin
  Result := 0;
  FLock.Acquire;
  try
    ReadEscalatorFrame(Video,Settings,Clock,Running);
    // 描画結果はセッションのバッファにある。再描画で上書きされる前にホストへ渡す。
    Pixels := FRenderer.Render(Width,Height,Settings,Clock,Running);
    if Pixels = nil then Exit;
    Video^.SetImageData(Pixels,Width,Height);
    Result := 1;
  finally
    FLock.Release;
  end;
end;

function EscalatorCreate(EffectID: Int64): Pointer; cdecl;
begin
  Result := nil;
  try
    Result := TEscalatorSession.Create;
  except
    // 生成できない場合はホストに nil を返す。
  end;
end;

procedure EscalatorDestroy(EffectID: Int64; UserData: Pointer); cdecl;
begin
  try
    TEscalatorSession(UserData).Free;
  except
    // Delphi 例外はホストへ伝播させない。
  end;
end;

// Video と配下のポインターは今回の呼び出しの間だけ有効。
function EscalatorProcVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
var
  Width, Height: Integer;
begin
  Result := 0;
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) or
    not Assigned(Video^.SetImageData) then Exit;
  if Video^.Scene <> nil then
  begin
    Width := Video^.Scene^.Width;
    Height := Video^.Scene^.Height;
  end else
  begin
    Width := Video^.Object_^.Width;
    Height := Video^.Object_^.Height;
  end;
  try
    Result := TEscalatorSession(Video^.UserData).Draw(Video,Width,Height);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Escalator render: '+E.Message));
  end;
end;

function GetEscalatorFilterTable: PFILTER_PLUGIN_TABLE;
begin
  Result := GetPluginTable;
  if not TableRegistered then
  begin
    SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_INPUT or FILTER_FLAG_USERDATA,
      'エスカレーター演出','SYNC',
      'エスカレーター演出 v1.1.0 / SYNC_Escalator'#13#10+
      'Copyright (c) 2026 VRAMの魔術師 / GPL-3.0-only',EscalatorProcVideo,nil);
    RegisterEscalatorParameters;
    Result^.Func_Create := EscalatorCreate;
    Result^.Func_Destroy := EscalatorDestroy;
    TableRegistered := True;
  end;
end;

end.
