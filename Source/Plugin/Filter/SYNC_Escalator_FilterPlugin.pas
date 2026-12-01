unit SYNC_Escalator_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 「エスカレーター」をメディアオブジェクトとして登録し、描画資源を管理する。

interface

uses
  AviUtl2FilterTypes;

const
  ESCALATOR_REQUIRED_VERSION = 2011600;

// DLL の初期化時に利用可能な描画 API を判定する。
procedure SetEscalatorHostVersion(Version: Cardinal);
// DLL が所有し解放する登録テーブルを返す。
function GetEscalatorFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses
  System.SysUtils, System.SyncObjs, Winapi.Windows, PluginFilterTable,
  Escalator_Renderer, Escalator_Parameters, Escalator_Settings;

type
  // ホストが作成・破棄するエフェクト単位の描画資源。描画中は共有バッファを排他する。
  TEscalatorSession = class
  private
    FLock: TCriticalSection;
    FRenderer: TEscalatorRenderer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Draw(Video: PFILTER_PROC_VIDEO);
  end;

var
  TableRegistered: Boolean;
  CameraAPIAvailable: Boolean;

procedure SetEscalatorHostVersion(Version: Cardinal);
begin
  CameraAPIAvailable := Version >= 2011700;
end;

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

// Video と設定項目は AviUtl2 所有。必要な値だけ描画中に取得する。
procedure TEscalatorSession.Draw(Video: PFILTER_PROC_VIDEO);
var
  Settings: TEscalatorSettings;
  Travel: Double;
  Direction: TTravelDirection;
begin
  FLock.Acquire;
  try
    ReadEscalatorFrame(Video,Settings,Travel,Direction);
    FRenderer.Draw(Video,Settings,Travel,Direction,CameraAPIAvailable);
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

function EscalatorProcVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
begin
  Result := 0; // DrawPoly で出力し、標準画像の二重描画を止める。
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) then Exit;
  try
    TEscalatorSession(Video^.UserData).Draw(Video);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Escalator render: '+E.Message));
  end;
end;

function GetEscalatorFilterTable: PFILTER_PLUGIN_TABLE;
var
  Table: PFILTER_PLUGIN_TABLE;
begin
  Table := GetPluginTable;
  if not TableRegistered then
  begin
    SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_INPUT or FILTER_FLAG_USERDATA,
      'エスカレーター','SYNC','エスカレーター / SYNC_Escalator v1.0.0',EscalatorProcVideo,nil);
    RegisterEscalatorParameters;
    Table^.Func_Create := EscalatorCreate;
    Table^.Func_Destroy := EscalatorDestroy;
    TableRegistered := True;
  end;
  Result := Table;
end;

end.
