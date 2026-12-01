unit Escalator_Details;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 乗降口の表示灯と、床へ貼り付ける文字の頂点を生成する。

interface

uses
  System.Types, Escalator_Settings, Escalator_Mesh;

type
  TFloorText = record
  private
    FText: string;
    FReady: Boolean;
    FSpans: TArray<TRect>;
    FBounds: TRect;
    procedure Update(const Text: string);
  public
    // 文字のラスタライズは入力変更時のみ。帯状の面を床面に沿わせる。
    procedure AddToMesh(var Mesh: TMeshBuilder; const Text: string; Color, FloorColor: Cardinal;
      Landing: TLanding; CenterZ, FloorY, AvailableWidth, AvailableDepth: Single);
  end;

// 乗降口側を向いた灯体と、停止・上り・下りで差し替える表示を追加する。
procedure AddSignal(var Housing: TMeshBuilder; var Displays: array of TMeshBuilder;
  Landing: TLanding; RailX, CombZ, FloorY: Single);

implementation

uses
  System.Math, System.Generics.Collections, Winapi.Windows;

procedure TFloorText.Update(const Text: string);
const
  SurfaceWidth = 1024;
  SurfaceHeight = 80;
  Margin = 4;
var
  DC: HDC;
  Dib: HBITMAP;
  Font: HFONT;
  SavedFont, SavedBitmap: HGDIOBJ;
  Info: TBitmapInfo;
  Bits: Pointer;
  Metrics: TSize;
  FontHeight, Row, Col, First: Integer;
  RowPixels: PCardinal;
  Runs: TList<TRect>;
  Run: TRect;

  function MakeFont(Height: Integer): HFONT;
  begin
    Result := CreateFontW(-Height,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
      OUT_TT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,
      DEFAULT_PITCH or FF_SWISS,'Yu Gothic UI');
  end;

begin
  if FReady and (FText = Text) then Exit;
  FReady := False;
  FSpans := nil;
  FBounds := Rect(SurfaceWidth,SurfaceHeight,0,0);
  if Text = '' then
  begin
    FText := '';
    FReady := True;
    Exit;
  end;

  DC := CreateCompatibleDC(0);
  if DC = 0 then Exit;
  Font := 0;
  Dib := 0;
  SavedFont := 0;
  SavedBitmap := 0;
  try
    FontHeight := 54;
    Font := MakeFont(FontHeight);
    if Font = 0 then Exit;
    SavedFont := SelectObject(DC,Font);
    if not GetTextExtentPoint32W(DC,PWideChar(Text),Length(Text),Metrics) then Exit;
    if Metrics.cx > SurfaceWidth-2*Margin then
    begin
      SelectObject(DC,SavedFont);
      DeleteObject(Font);
      FontHeight := Max(1,Trunc(FontHeight*(SurfaceWidth-2*Margin)/Metrics.cx));
      Font := MakeFont(FontHeight);
      if Font = 0 then Exit;
      SelectObject(DC,Font);
    end;

    Info := Default(TBitmapInfo);
    Info.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
    Info.bmiHeader.biWidth := SurfaceWidth;
    Info.bmiHeader.biHeight := -SurfaceHeight;
    Info.bmiHeader.biPlanes := 1;
    Info.bmiHeader.biBitCount := 32;
    Info.bmiHeader.biCompression := BI_RGB;
    Bits := nil;
    Dib := CreateDIBSection(DC,Info,DIB_RGB_COLORS,Bits,0,0);
    if (Dib = 0) or (Bits = nil) then Exit;
    SavedBitmap := SelectObject(DC,Dib);
    FillChar(Bits^,SurfaceWidth*SurfaceHeight*SizeOf(Cardinal),0);
    SetBkMode(DC,TRANSPARENT);
    SetTextColor(DC,RGB(255,255,255));
    if not TextOutW(DC,Margin,0,PWideChar(Text),Length(Text)) then Exit;
    GdiFlush;

    Runs := TList<TRect>.Create;
    try
      // Unicode の字形は Windows のインストール済みフォントから得る。
      for Row := 0 to SurfaceHeight-1 do
      begin
        RowPixels := PCardinal(NativeUInt(Bits)+NativeUInt(Row*SurfaceWidth*SizeOf(Cardinal)));
        Col := 0;
        while Col < SurfaceWidth do
        begin
          if (RowPixels^ and $FF) < 112 then
          begin
            Inc(RowPixels);
            Inc(Col);
            Continue;
          end;
          First := Col;
          repeat
            Inc(RowPixels);
            Inc(Col);
          until (Col >= SurfaceWidth) or ((RowPixels^ and $FF) < 112);
          Run := Rect(First,Row,Col,Row+1);
          Runs.Add(Run);
          FBounds.Left := Min(FBounds.Left,Run.Left);
          FBounds.Right := Max(FBounds.Right,Run.Right);
          FBounds.Top := Min(FBounds.Top,Run.Top);
          FBounds.Bottom := Max(FBounds.Bottom,Run.Bottom);
        end;
      end;
      FSpans := Runs.ToArray;
    finally
      Runs.Free;
    end;
    FText := Text;
    FReady := True;
  finally
    if SavedBitmap <> 0 then SelectObject(DC,SavedBitmap);
    if SavedFont <> 0 then SelectObject(DC,SavedFont);
    if Dib <> 0 then DeleteObject(Dib);
    if Font <> 0 then DeleteObject(Font);
    DeleteDC(DC);
  end;
end;

procedure TFloorText.AddToMesh(var Mesh: TMeshBuilder; const Text: string;
  Color, FloorColor: Cardinal; Landing: TLanding; CenterZ, FloorY, AvailableWidth, AvailableDepth: Single);
var
  Scale, Direction, MidX, MidY, HalfW, HalfD, NearZ, FarZ, X0, X1, X, Z0, Z1: Single;
  Row, Index: Integer;

  procedure Plate(Ink: Cardinal; Left, Right, Bottom, Top: Single);
  var
    A, B, C, D: TVec3;
  begin
    A := Vec(Direction*Left,FloorY,CenterZ+Direction*Bottom);
    B := Vec(Direction*Right,FloorY,CenterZ+Direction*Bottom);
    C := Vec(Direction*Right,FloorY,CenterZ+Direction*Top);
    D := Vec(Direction*Left,FloorY,CenterZ+Direction*Top);
    Mesh.Face(Ink,A,B,C,D);
  end;

begin
  Update(Text);
  HalfW := 0.5*AvailableWidth;
  HalfD := 0.5*AvailableDepth;
  Direction := 1;
  if Landing = ldUpper then Direction := -1;
  if Length(FSpans) = 0 then
  begin
    Plate(FloorColor,-HalfW,HalfW,-HalfD,HalfD);
    Exit;
  end;
  Scale := Min(AvailableWidth/FBounds.Width,AvailableDepth/FBounds.Height);
  MidX := (FBounds.Left+FBounds.Right)*0.5;
  MidY := (FBounds.Top+FBounds.Bottom)*0.5;
  X0 := (FBounds.Left-MidX)*Scale;
  X1 := (FBounds.Right-MidX)*Scale;
  NearZ := (MidY-FBounds.Bottom)*Scale;
  FarZ := (MidY-FBounds.Top)*Scale;
  // 文字と周囲の床を同一平面の分割面にする。重ね描きで文字が隠れることを防ぐ。
  Plate(FloorColor,-HalfW,X0,-HalfD,HalfD);
  Plate(FloorColor,X1,HalfW,-HalfD,HalfD);
  Plate(FloorColor,X0,X1,-HalfD,NearZ);
  Plate(FloorColor,X0,X1,FarZ,HalfD);
  Index := 0;
  for Row := FBounds.Top to FBounds.Bottom-1 do
  begin
    Z0 := (MidY-Row-1)*Scale;
    Z1 := (MidY-Row)*Scale;
    X := X0;
    while (Index < Length(FSpans)) and (FSpans[Index].Top = Row) do
    begin
      Plate(FloorColor,X,(FSpans[Index].Left-MidX)*Scale,Z0,Z1);
      X := (FSpans[Index].Right-MidX)*Scale;
      Plate(Color,(FSpans[Index].Left-MidX)*Scale,X,Z0,Z1);
      Inc(Index);
    end;
    Plate(FloorColor,X,X1,Z0,Z1);
  end;
end;

procedure AddSignal(var Housing: TMeshBuilder; var Displays: array of TMeshBuilder;
  Landing: TLanding; RailX, CombZ, FloorY: Single);
const
  Bezel = $3D494E;
  LensOff = $161D20;
  Green = $31F277;
  Red = $F34249;
  Bar = $FFF2EB;
  HousingWidth = 11.6;
  HousingHeight = 14.0;
  Tilt = 0.24;
  OuterZ = 34;
  LensDepth = 0.08;
var
  Direction, CenterX, CenterZ, CenterY, Sign: Single;
  A, B, C, D, BackA, BackB, BackC, BackD: TVec3;
  State: TTravelDirection;
  I: Integer;
  Angle, Next: Single;

  function Point(U, V, Front: Single): TVec3;
  begin
    Result := Vec(CenterX+Direction*U,CenterY-V,CenterZ+Direction*(V*Tilt-Front));
  end;

  procedure RectOnCase(var Mesh: TMeshBuilder; Color: Cardinal;
    Left, Bottom, Right, Top, Front: Single);
  begin
    Mesh.Face(Color,Point(Left,Bottom,Front),Point(Right,Bottom,Front),
      Point(Right,Top,Front),Point(Left,Top,Front));
  end;

begin
  Direction := 1;
  if Landing = ldUpper then Direction := -1;
  CenterX := Direction*RailX;
  CenterZ := CombZ-Direction*OuterZ;
  CenterY := FloorY-0.5*HousingHeight;
  A := Point(-0.5*HousingWidth,-0.5*HousingHeight,0);
  B := Point(0.5*HousingWidth,-0.5*HousingHeight,0);
  C := Point(0.5*HousingWidth,0.5*HousingHeight,0);
  D := Point(-0.5*HousingWidth,0.5*HousingHeight,0);
  BackA := Point(-0.5*HousingWidth,-0.5*HousingHeight,-9);
  BackB := Point(0.5*HousingWidth,-0.5*HousingHeight,-9);
  BackC := Point(0.5*HousingWidth,0.5*HousingHeight,-9);
  BackD := Point(-0.5*HousingWidth,0.5*HousingHeight,-9);
  Housing.Face(Bezel,A,B,C,D);
  Housing.Face(Bezel,A,D,BackD,BackA);
  Housing.Face(Bezel,B,BackB,BackC,C);
  Housing.Face(Bezel,C,BackC,BackD,D);
  Housing.Face(Bezel,BackA,BackD,BackC,BackB);
  Housing.Face(Bezel,A,BackA,BackB,B);
  RectOnCase(Housing,LensOff,-4.7,-5.7,4.7,5.7,LensDepth);

  for State := Low(TTravelDirection) to High(TTravelDirection) do
    if ((Landing = ldLower) and (State = tdUp)) or
      ((Landing = ldUpper) and (State = tdDown)) then
    begin
      Sign := Direction;
      RectOnCase(Displays[Ord(State)],Green,-1.15,Min(-4*Sign,0.1*Sign),
        1.15,Max(-4*Sign,0.1*Sign),2*LensDepth);
      if Sign > 0 then
        Displays[Ord(State)].Face(Green,Point(-3.6,0.1,2*LensDepth),
          Point(3.6,0.1,2*LensDepth),Point(0,4.1,2*LensDepth),Point(0,4.1,2*LensDepth))
      else
        Displays[Ord(State)].Face(Green,Point(3.6,-0.1,2*LensDepth),
          Point(-3.6,-0.1,2*LensDepth),Point(0,-4.1,2*LensDepth),Point(0,-4.1,2*LensDepth));
    end else
    begin
      for I := 0 to 15 do
      begin
        Angle := I*Pi/8;
        Next := (I+1)*Pi/8;
        Displays[Ord(State)].Face(Red,Point(0,0,2*LensDepth),
          Point(3.85*Cos(Angle),3.85*Sin(Angle),2*LensDepth),
          Point(3.85*Cos(Next),3.85*Sin(Next),2*LensDepth),Point(0,0,2*LensDepth));
      end;
      RectOnCase(Displays[Ord(State)],Bar,-2.8,-0.75,2.8,0.75,3*LensDepth);
    end;
end;

end.
