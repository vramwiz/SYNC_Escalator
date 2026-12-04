unit Escalator_Details;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 乗降口の表示灯と、床・案内板に使う文字の頂点を生成する。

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
    // 文字のラスタライズは入力変更時のみ。TowardsUpper は文字の上端を +Z 側へ向ける。
    procedure AddToMesh(var Mesh: TMeshBuilder; const Text: string; Color, FloorColor: Cardinal;
      ShowGround, TowardsUpper: Boolean; CenterZ, FloorY, AvailableWidth, AvailableDepth: Single);
    procedure AddToSign(var Mesh: TMeshBuilder; const Text: string; Color: Cardinal;
      CenterX, CenterY, Z, AvailableWidth, AvailableHeight: Single);
  end;

// 乗降口側を向いた灯体と、停止・上り・下りで差し替える表示を追加する。
procedure AddSignal(var Housing: TMeshBuilder; var Displays: array of TMeshBuilder;
  Landing: TLanding; RailX, CombZ, FloorY: Single; Tint: Cardinal; Flat: Boolean);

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
  Color, FloorColor: Cardinal; ShowGround, TowardsUpper: Boolean; CenterZ, FloorY, AvailableWidth, AvailableDepth: Single);
var
  Scale, Direction, MidX, MidY, HalfW, HalfD, NearZ, FarZ, X0, X1, X, Z0, Z1: Single;
  Row, Index: Integer;

  procedure Plate(Ink: Cardinal; Left, Right, Bottom, Top: Single; Background: Boolean = True);
  var
    A, B, C, D: TVec3;
  begin
    if Background and not ShowGround then Exit;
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
  if Length(FSpans) = 0 then
  begin
    Plate(FloorColor,-HalfW,HalfW,-HalfD,HalfD);
    Exit;
  end;
  if not TowardsUpper then Direction := -1;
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
      Plate(Color,(FSpans[Index].Left-MidX)*Scale,X,Z0,Z1,False);
      Inc(Index);
    end;
    Plate(FloorColor,X,X1,Z0,Z1);
  end;
end;

procedure TFloorText.AddToSign(var Mesh: TMeshBuilder; const Text: string; Color: Cardinal;
  CenterX, CenterY, Z, AvailableWidth, AvailableHeight: Single);
var
  Span: TRect;
  GlyphScale, MidX, MidY, X0, X1, Y0, Y1: Single;
begin
  Update(Text);
  if Length(FSpans) = 0 then Exit;
  GlyphScale := Min(AvailableWidth/FBounds.Width,AvailableHeight/FBounds.Height);
  MidX := (FBounds.Left+FBounds.Right)*0.5;
  MidY := (FBounds.Top+FBounds.Bottom)*0.5;
  for Span in FSpans do
  begin
    X0 := CenterX+(Span.Left-MidX)*GlyphScale;
    X1 := CenterX+(Span.Right-MidX)*GlyphScale;
    Y0 := CenterY+(Span.Top-MidY)*GlyphScale;
    Y1 := CenterY+(Span.Bottom-MidY)*GlyphScale;
    Mesh.Face(Color,Vec(X0,Y1,Z),Vec(X1,Y1,Z),Vec(X1,Y0,Z),Vec(X0,Y0,Z));
  end;
end;

procedure AddSignal(var Housing: TMeshBuilder; var Displays: array of TMeshBuilder;
  Landing: TLanding; RailX, CombZ, FloorY: Single; Tint: Cardinal; Flat: Boolean);
const
  Bezel = $3D494E;
  LensOff = $161D20;
  Green = $31F277;
  Red = $F34249;
  Bar = $FFF2EB;
  HousingWidth = 11.6;
  HousingHeight = 14.0;
  HousingDepth = 13.5; // 折り返し下の台座に表示灯をつなぐ。
  Tilt = 0.24;
  OuterZ = 34;
  LensHalfWidth = 4.7;
  LensHalfHeight = 5.7;
  LensColumns = 32;
  LensRows = 36;
var
  Direction, CenterX, CenterZ, CenterY: Single;
  LensStepX, LensStepY, Bottom, Top: Single;
  A, B, C, D, BackA, BackB, BackC, BackD: TVec3;
  State: TTravelDirection;
  Row, Col, First: Integer;
  Color, Next: Cardinal;
  Entering: Boolean;

  function Point(U, V, Front: Single): TVec3;
  begin
    Result := Vec(CenterX+Direction*U,CenterY-V,CenterZ+Direction*(V*Tilt-Front));
  end;

  procedure RectOnCase(var Mesh: TMeshBuilder; Color: Cardinal;
    Left, Bottom, Right, Top, Front: Single);
  begin
    Mesh.Face(TintColor(Color,Tint),Point(Left,Bottom,Front),Point(Right,Bottom,Front),
      Point(Right,Top,Front),Point(Left,Top,Front));
  end;

  function LensColor(Col, Row: Integer): Cardinal;
  var
    U, V: Single;
  begin
    Result := LensOff;
    U := -LensHalfWidth+(Col+0.5)*LensStepX;
    V := -LensHalfHeight+(Row+0.5)*LensStepY;
    if Entering then
    begin
      if not Flat then V := Direction*V;
      if ((V >= -4) and (V < 0.15) and (Abs(U) <= 1.15)) or
        ((V >= 0.15) and (V <= 4.3) and (Abs(U) <= 3.75*(4.3-V)/4.15)) then
        Result := Green;
    end else if Sqr(U)+Sqr(V) <= Sqr(3.85) then
    begin
      Result := Red;
      if (Abs(V) < 0.7) and (Abs(U) < 2.8) then Result := Bar;
    end;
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
  BackA := Point(-0.5*HousingWidth,-0.5*HousingHeight,-HousingDepth);
  BackB := Point(0.5*HousingWidth,-0.5*HousingHeight,-HousingDepth);
  BackC := Point(0.5*HousingWidth,0.5*HousingHeight,-HousingDepth);
  BackD := Point(-0.5*HousingWidth,0.5*HousingHeight,-HousingDepth);
  // 正面は枠とレンズの分割面。表示が枠の背後で欠けないようにする。
  RectOnCase(Housing,Bezel,-0.5*HousingWidth,-0.5*HousingHeight,
    -LensHalfWidth,0.5*HousingHeight,0);
  RectOnCase(Housing,Bezel,LensHalfWidth,-0.5*HousingHeight,
    0.5*HousingWidth,0.5*HousingHeight,0);
  RectOnCase(Housing,Bezel,-LensHalfWidth,-0.5*HousingHeight,LensHalfWidth,-LensHalfHeight,0);
  RectOnCase(Housing,Bezel,-LensHalfWidth,LensHalfHeight,LensHalfWidth,0.5*HousingHeight,0);
  Housing.Face(Bezel,A,D,BackD,BackA);
  Housing.Face(Bezel,B,BackB,BackC,C);
  Housing.Face(Bezel,C,BackC,BackD,D);
  Housing.Face(Bezel,BackA,BackD,BackC,BackB);
  Housing.Face(Bezel,A,BackA,BackB,B);
  LensStepX := 2*LensHalfWidth/LensColumns;
  LensStepY := 2*LensHalfHeight/LensRows;
  for State := Low(TTravelDirection) to High(TTravelDirection) do
  begin
    Entering := ((Landing = ldLower) and (State = tdUp)) or
      ((Landing = ldUpper) and (State = tdDown));
    for Row := 0 to LensRows-1 do
    begin
      Bottom := -LensHalfHeight+Row*LensStepY;
      Top := -LensHalfHeight+(Row+1)*LensStepY;
      First := 0;
      Color := LensColor(0,Row);
      for Col := 1 to LensColumns do
      begin
        Next := $FFFFFFFF;
        if Col < LensColumns then Next := LensColor(Col,Row);
        if Next = Color then Continue;
        RectOnCase(Displays[Ord(State)],Color,-LensHalfWidth+First*LensStepX,
          Bottom,-LensHalfWidth+Col*LensStepX,Top,0);
        First := Col;
        Color := Next;
      end;
    end;
  end;
end;

end.
