; ==========================================================
; FOUR PLAYER LUDO - WIN32 GUI VERSION  (MASM x86, no Irvine32)
;
; Same game rules as the console version:
;   * tokens[] holds 16 values (player*4 + token)
;   * -1 = home, 0-51 = track, 52-55 = final path, 56 = finished
;   * start squares: player*13  ->  0, 13, 26, 39
;   * 8 safe squares (4 starts + stars at 8, 21, 34, 47)
;   * three sixes in a row = turn lost
;   * a 6 gives an extra turn only if a token actually moved
;
; Controls:  click ROLL DICE (or Space/Enter), then click a ringed
;            token (or press 1-4).   Q / Esc = quit.
;            Game over:  Y = play again, N = quit.
;
; Build:  see build.bat   (ml /c /coff /Cp , link /subsystem:windows)
; ==========================================================
.386
.model flat

; ---------------- Windows API (stdcall, decorated names) ----------------
EXTERN _GetModuleHandleA@4:PROC
EXTERN _ExitProcess@4:PROC
EXTERN _GetTickCount@0:PROC
EXTERN _lstrlenA@4:PROC
EXTERN _lstrcpyA@8:PROC
EXTERN _lstrcatA@8:PROC

EXTERN _LoadCursorA@8:PROC
EXTERN _RegisterClassExA@4:PROC
EXTERN _AdjustWindowRect@12:PROC
EXTERN _CreateWindowExA@48:PROC
EXTERN _ShowWindow@8:PROC
EXTERN _UpdateWindow@4:PROC
EXTERN _GetMessageA@16:PROC
EXTERN _TranslateMessage@4:PROC
EXTERN _DispatchMessageA@4:PROC
EXTERN _DefWindowProcA@16:PROC
EXTERN _PostQuitMessage@4:PROC
EXTERN _DestroyWindow@4:PROC
EXTERN _BeginPaint@8:PROC
EXTERN _EndPaint@8:PROC
EXTERN _InvalidateRect@12:PROC
EXTERN _FillRect@12:PROC

EXTERN _CreateSolidBrush@4:PROC
EXTERN _DeleteObject@4:PROC
EXTERN _SelectObject@8:PROC
EXTERN _CreatePen@12:PROC
EXTERN _Ellipse@20:PROC
EXTERN _Polygon@12:PROC
EXTERN _SetBkMode@8:PROC
EXTERN _SetTextColor@8:PROC
EXTERN _TextOutA@20:PROC
EXTERN _CreateFontA@56:PROC
EXTERN _CreateCompatibleDC@4:PROC
EXTERN _CreateCompatibleBitmap@12:PROC
EXTERN _BitBlt@36:PROC
EXTERN _DeleteDC@4:PROC

; ---------------- constants ----------------
CELL        EQU 40
BX0         EQU 10                  ; board left
BY0         EQU 10                  ; board top
CLIENT_W    EQU 900
CLIENT_H    EQU 620

ST_ROLL     EQU 0                   ; waiting for a dice roll
ST_PICK     EQU 1                   ; waiting for a token choice
ST_NEXT     EQU 2                   ; turn over, waiting for a click
ST_OVER     EQU 3                   ; game over

COL_BG      EQU 00302824h
COL_GRID    EQU 00504646h
COL_CELL    EQU 00F5F5F5h
COL_SAFE    EQU 0096ECFFh
COL_WHITE   EQU 00FFFFFFh
COL_BLACK   EQU 00101010h
COL_DARK    EQU 00202020h
COL_GREY    EQU 00B4B4B4h
COL_GOLD    EQU 0000D7FFh
COL_BTNOFF  EQU 00606060h

; ---------------- macros ----------------
; push the address of a data symbol without clobbering any register
PUSHOFF MACRO sym
    push eax
    mov eax, OFFSET sym
    xchg eax, [esp]
ENDM

; store the address of a string into a pointer variable (uses EAX)
SETMSG MACRO var, sym
    mov eax, OFFSET sym
    mov var, eax
ENDM

; FillRectC(l,t,r,b,color)
FILL MACRO l, t, r, b, c
    push c
    push b
    push r
    push t
    push l
    call FillRectC
ENDM

; TextAt(x,y,pString,color) with a literal string symbol
TXTS MACRO x, y, sym, c
    push c
    push eax
    mov eax, OFFSET sym
    xchg eax, [esp]
    push y
    push x
    call TextAt
ENDM

; TextAt(x,y,pString,color) with a pointer variable
TXTV MACRO x, y, v, c
    push c
    push v
    push y
    push x
    call TextAt
ENDM

; Tri(x1,y1,x2,y2,x3,y3,color)
TRIANGLE MACRO x1, y1, x2, y2, x3, y3, c
    push c
    push y3
    push x3
    push y2
    push x2
    push y1
    push x1
    call Tri
ENDM

; create a font: height, weight, destination variable
MKFONT MACRO h, w, dest
    push eax
    mov eax, OFFSET fontFace
    xchg eax, [esp]
    push 0
    push 4
    push 0
    push 0
    push 1
    push 0
    push 0
    push 0
    push w
    push 0
    push 0
    push 0
    push h
    call _CreateFontA@56
    mov dest, eax
ENDM

; ==========================================================
.data

tokens      DWORD 16 DUP(-1)

gCur        DWORD 0                 ; current player 0..3
gDice       DWORD 0                 ; last dice value (0 = none yet)
gSix        DWORD 0                 ; sixes in a row
gRolls      DWORD 0                 ; total rolls
gSquare     DWORD 0                 ; board square of the moved token
gCaptured   DWORD 0
gState      DWORD 0
gSeed       DWORD 12345
gMsg1       DWORD 0                 ; pointers to the two status lines
gMsg2       DWORD 0

gInst       DWORD 0
gHwnd       DWORD 0
gDC         DWORD 0                 ; memory DC used while painting
gOldBmp     DWORD 0
gOldBrush   DWORD 0
gOldPen     DWORD 0
hFontBig    DWORD 0
hFontMed    DWORD 0
hFontSmall  DWORD 0

tmpRect     DWORD 0, 0, 0, 0
triPts      DWORD 6 DUP(0)
adjRect     DWORD 0, 0, CLIENT_W, CLIENT_H
ps          DWORD 16 DUP(0)         ; PAINTSTRUCT (64 bytes)
winMsg      DWORD 7 DUP(0)          ; MSG (28 bytes)
numBuf      BYTE 64 DUP(0)
winBuf      BYTE 64 DUP(0)

; WNDCLASSEXA
wcSize      DWORD 48
wcStyle     DWORD 3                 ; CS_HREDRAW | CS_VREDRAW
wcProc      DWORD 0
wcClsExtra  DWORD 0
wcWndExtra  DWORD 0
wcInst      DWORD 0
wcIcon      DWORD 0
wcCursor    DWORD 0
wcBrush     DWORD 0
wcMenu      DWORD 0
wcName      DWORD 0
wcIconSm    DWORD 0

className   BYTE "LudoWnd",0
winTitle    BYTE "Four Player Ludo",0
fontFace    BYTE "Segoe UI",0

; ---- text ----
txtTitle    BYTE "LUDO",0
txtTurn     BYTE "Turn:",0
txtScore    BYTE "SCOREBOARD",0
txtOf4      BYTE "/4",0
txtLeg1     BYTE "Ringed squares = safe squares",0
txtLeg2     BYTE "Q / Esc = quit",0
msgFin      BYTE "Finished: ",0
msgRollsTxt BYTE "Total dice rolls: ",0

msgPromptRoll BYTE "Roll the dice!",0
msgPick     BYTE "Click a ringed token (or 1-4)",0
msgBad      BYTE "That token can't move!",0
msgNoMove   BYTE "No token can move! (click)",0
msgThreeSix BYTE "Three 6s in a row! Turn lost.",0
msgCapture  BYTE "Opponent token captured!",0
msgExtra    BYTE "You rolled a 6! Roll again.",0
msgWon      BYTE " WON THE GAME!",0
msgAgain    BYTE "Play again? (Y / N)",0
msgEmpty    BYTE 0

lblRoll     BYTE "ROLL DICE",0
lblPick     BYTE "PICK A TOKEN",0
lblNext     BYTE "CONTINUE",0
lblAgain    BYTE "PLAY AGAIN",0
btnLabels   DWORD lblRoll, lblPick, lblNext, lblAgain

nameRed     BYTE "RED",0
nameGreen   BYTE "GREEN",0
nameYellow  BYTE "YELLOW",0
nameBlue    BYTE "BLUE",0
names       DWORD nameRed, nameGreen, nameYellow, nameBlue

digits      BYTE "1",0,"2",0,"3",0,"4",0

; ---- colours (COLORREF = 00BBGGRR) ----
playerColor DWORD 002F32DCh, 0043A02Eh, 001EBEF0h, 00DC6E28h   ; red green yellow blue
playerLight DWORD 009696F0h, 0096D28Ch, 0078E1FAh, 00F5B48Ch

; ---- dice pip patterns (3x3 grid, bit = row*3+col) ----
diceMask    DWORD 0, 010h, 101h, 111h, 145h, 155h, 16Dh

; ---- board geometry (cell coordinates on the 15x15 grid) ----
; 52 track squares, clockwise, starting at RED's start square
trackX      BYTE 1,2,3,4,5, 6,6,6,6,6,6, 7,8
            BYTE 8,8,8,8,8, 9,10,11,12,13,14, 14,14
            BYTE 13,12,11,10,9, 8,8,8,8,8,8, 7,6
            BYTE 6,6,6,6,6, 5,4,3,2,1,0, 0,0
trackY      BYTE 6,6,6,6,6, 5,4,3,2,1,0, 0,0
            BYTE 1,2,3,4,5, 6,6,6,6,6,6, 7,8
            BYTE 8,8,8,8,8, 9,10,11,12,13,14, 14,14
            BYTE 13,12,11,10,9, 8,8,8,8,8,8, 7,6

; home bases: 4 token slots per player
homeX       BYTE 1,4,1,4,   10,13,10,13,   10,13,10,13,   1,4,1,4
homeY       BYTE 1,1,4,4,   1,1,4,4,       10,10,13,13,   10,10,13,13

; final paths (positions 52..56 -> 5 cells per player)
colX        BYTE 1,2,3,4,5,   7,7,7,7,7,   13,12,11,10,9,   7,7,7,7,7
colY        BYTE 7,7,7,7,7,   1,2,3,4,5,   7,7,7,7,7,       13,12,11,10,9

; corner blocks (cell coordinates of top-left corner)
blkX        BYTE 0,9,9,0
blkY        BYTE 0,0,9,9

; ==========================================================
.code

; ==========================================================
; main : register class, create window, message loop
; ==========================================================
_main PROC                          ; alias so /entry:main works with any linker
    jmp main
_main ENDP

main PROC
    push 0
    call _GetModuleHandleA@4
    mov gInst, eax
    mov wcInst, eax
    mov eax, OFFSET WndProc
    mov wcProc, eax
    mov eax, OFFSET className
    mov wcName, eax

    push 32512                      ; IDC_ARROW
    push 0
    call _LoadCursorA@8
    mov wcCursor, eax

    PUSHOFF wcSize
    call _RegisterClassExA@4

    ; window size so that the CLIENT area is CLIENT_W x CLIENT_H
    push 0
    push 00CA0000h                  ; WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX
    PUSHOFF adjRect
    call _AdjustWindowRect@12
    mov eax, adjRect+8
    sub eax, adjRect
    mov ecx, adjRect+12
    sub ecx, adjRect+4

    push 0                          ; lpParam
    push gInst
    push 0                          ; hMenu
    push 0                          ; parent
    push ecx                        ; height
    push eax                        ; width
    push 80000000h                  ; CW_USEDEFAULT
    push 80000000h
    push 10CA0000h                  ; style | WS_VISIBLE
    PUSHOFF winTitle
    PUSHOFF className
    push 0
    call _CreateWindowExA@48
    mov gHwnd, eax

    push 1
    push gHwnd
    call _ShowWindow@8
    push gHwnd
    call _UpdateWindow@4

MainLoop:
    push 0
    push 0
    push 0
    PUSHOFF winMsg
    call _GetMessageA@16
    cmp eax, 0
    jle MainDone
    PUSHOFF winMsg
    call _TranslateMessage@4
    PUSHOFF winMsg
    call _DispatchMessageA@4
    jmp MainLoop

MainDone:
    push DWORD PTR winMsg+8
    call _ExitProcess@4
main ENDP


; ==========================================================
; WndProc(hwnd, msg, wParam, lParam)
; ==========================================================
WndProc PROC
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi

    mov eax, [ebp+12]
    cmp eax, 1                      ; WM_CREATE
    je WPCreate
    cmp eax, 0Fh                    ; WM_PAINT
    je WPPaint
    cmp eax, 14h                    ; WM_ERASEBKGND
    je WPErase
    cmp eax, 201h                   ; WM_LBUTTONDOWN
    je WPClick
    cmp eax, 100h                   ; WM_KEYDOWN
    je WPKey
    cmp eax, 2                      ; WM_DESTROY
    je WPDestroy

    push DWORD PTR [ebp+20]
    push DWORD PTR [ebp+16]
    push DWORD PTR [ebp+12]
    push DWORD PTR [ebp+8]
    call _DefWindowProcA@16
    jmp WPExit

WPCreate:
    mov eax, [ebp+8]
    mov gHwnd, eax
    MKFONT -30, 700, hFontBig
    MKFONT -20, 700, hFontMed
    MKFONT -16, 400, hFontSmall
    call _GetTickCount@0
    mov gSeed, eax
    call NewGame
    xor eax, eax
    jmp WPExit

WPPaint:
    call Paint
    xor eax, eax
    jmp WPExit

WPErase:
    mov eax, 1
    jmp WPExit

WPClick:
    mov eax, [ebp+20]
    movzx ecx, ax                   ; x
    shr eax, 16                     ; y
    push eax
    push ecx
    call OnClick
    call Redraw
    xor eax, eax
    jmp WPExit

WPKey:
    push DWORD PTR [ebp+16]
    call OnKey
    call Redraw
    xor eax, eax
    jmp WPExit

WPDestroy:
    push 0
    call _PostQuitMessage@4
    xor eax, eax

WPExit:
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 16
WndProc ENDP


Redraw PROC
    push 0
    push 0
    push gHwnd
    call _InvalidateRect@12
    ret
Redraw ENDP


; ==========================================================
;                       GAME LOGIC
; ==========================================================

; ---- NewGame : reset everything ----
NewGame PROC
    xor ecx, ecx
NGLoop:
    mov tokens[ecx*4], -1
    inc ecx
    cmp ecx, 16
    jl NGLoop
    mov gCur, 0
    mov gDice, 0
    mov gSix, 0
    mov gRolls, 0
    mov gState, ST_ROLL
    SETMSG gMsg1, msgPromptRoll
    SETMSG gMsg2, msgEmpty
    ret
NewGame ENDP


; ---- IsLegal : ECX = token 0..3 of current player -> EAX = 1/0 ----
IsLegal PROC
    push ebx
    push esi
    mov esi, gCur
    shl esi, 2
    add esi, ecx
    mov ebx, tokens[esi*4]
    cmp ebx, -1
    je ILHome
    add ebx, gDice                  ; on board: legal if result <= 56
    cmp ebx, 56
    jle ILYes
    xor eax, eax
    jmp ILEnd
ILHome:
    cmp gDice, 6                    ; at home: legal only with a 6
    je ILYes
    xor eax, eax
    jmp ILEnd
ILYes:
    mov eax, 1
ILEnd:
    pop esi
    pop ebx
    ret
IsLegal ENDP


; ---- CanMove : EAX = 1 if ANY token of current player can move ----
CanMove PROC
    push ecx
    xor ecx, ecx
CMLoop:
    call IsLegal
    cmp eax, 1
    je CMDone
    inc ecx
    cmp ecx, 4
    jl CMLoop
    xor eax, eax
CMDone:
    pop ecx
    ret
CanMove ENDP


; ---- CountDone : EAX = player -> EAX = number of finished tokens ----
CountDone PROC
    push ebx
    push ecx
    push edx
    push esi
    shl eax, 2
    mov esi, eax
    xor ebx, ebx
    xor ecx, ecx
CDLoop:
    lea edx, [esi+ecx]
    cmp tokens[edx*4], 56
    jne CDNext
    inc ebx
CDNext:
    inc ecx
    cmp ecx, 4
    jl CDLoop
    mov eax, ebx
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
CountDone ENDP


; ---- CheckCapture : send opponents on gSquare home ----
CheckCapture PROC
    push eax
    push ebx
    push ecx
    push edx
    xor ecx, ecx                    ; token 0..15
CCLoop:
    mov eax, ecx
    shr eax, 2                      ; owner
    cmp eax, gCur
    je CCNext
    mov ebx, tokens[ecx*4]
    cmp ebx, 0
    jl CCNext                       ; at home
    cmp ebx, 52
    jge CCNext                      ; final path / finished
    imul eax, 13
    add eax, ebx
    xor edx, edx
    mov ebx, 52
    div ebx                         ; edx = opponent's board square
    cmp edx, gSquare
    jne CCNext
    mov tokens[ecx*4], -1
    mov gCaptured, 1
CCNext:
    inc ecx
    cmp ecx, 16
    jl CCLoop
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
CheckCapture ENDP


; ---- Advance : hand the turn to the next player ----
Advance PROC
    mov gSix, 0
    mov eax, gCur
    inc eax
    and eax, 3
    mov gCur, eax
    mov gState, ST_ROLL
    SETMSG gMsg1, msgPromptRoll
    ret
Advance ENDP


; ---- OnNext : player acknowledged "no move" / "three sixes" ----
OnNext PROC
    cmp gState, ST_NEXT
    jne ONExit
    call Advance
    SETMSG gMsg2, msgEmpty
ONExit:
    ret
OnNext ENDP


; ---- OnRoll : roll the dice ----
OnRoll PROC
    cmp gState, ST_ROLL
    jne ORExit

    imul eax, gSeed, 1664525        ; simple LCG random generator
    add eax, 1013904223
    mov gSeed, eax
    shr eax, 16
    xor edx, edx
    mov ecx, 6
    div ecx
    inc edx
    mov gDice, edx
    inc gRolls
    SETMSG gMsg2, msgEmpty

    cmp gDice, 6
    je ORSix
    mov gSix, 0
    jmp ORCheck
ORSix:
    inc gSix
    cmp gSix, 3
    jne ORCheck
    SETMSG gMsg1, msgThreeSix       ; third six -> turn lost
    mov gState, ST_NEXT
    ret

ORCheck:
    call CanMove
    cmp eax, 0
    jne ORPick
    SETMSG gMsg1, msgNoMove         ; no move = no extra turn
    mov gState, ST_NEXT
    ret
ORPick:
    SETMSG gMsg1, msgPick
    mov gState, ST_PICK
ORExit:
    ret
OnRoll ENDP


; ---- OnPick(token 0..3) : move the chosen token ----
OnPick PROC
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi

    cmp gState, ST_PICK
    jne OPExit
    mov ecx, [ebp+8]
    call IsLegal
    cmp eax, 0
    jne OPLegal
    SETMSG gMsg2, msgBad
    jmp OPExit

OPLegal:
    mov esi, gCur
    shl esi, 2
    add esi, [ebp+8]                ; index into tokens[]
    mov ebx, tokens[esi*4]
    cmp ebx, -1
    je OPFromHome
    add ebx, gDice
    jmp OPDoMove
OPFromHome:
    xor ebx, ebx                    ; leaves home onto position 0
OPDoMove:
    mov tokens[esi*4], ebx
    SETMSG gMsg2, msgEmpty
    cmp ebx, 52                     ; final path: no capture
    jge OPCheckWin

    ; board square = (player*13 + newPosition) mod 52
    mov eax, gCur
    imul eax, 13
    add eax, ebx
    xor edx, edx
    mov ecx, 52
    div ecx
    mov gSquare, edx

    ; safe squares: square mod 13 is 0 (starts) or 8 (stars)
    mov eax, edx
    xor edx, edx
    mov ecx, 13
    div ecx
    cmp edx, 0
    je OPCheckWin
    cmp edx, 8
    je OPCheckWin

    mov gCaptured, 0
    call CheckCapture
    cmp gCaptured, 0
    je OPCheckWin
    SETMSG gMsg2, msgCapture

OPCheckWin:
    mov eax, gCur
    call CountDone
    cmp eax, 4
    je OPWon

    cmp gDice, 6                    ; six + a token moved = extra turn
    jne OPNextPlayer
    SETMSG gMsg1, msgExtra
    mov gState, ST_ROLL
    jmp OPExit

OPNextPlayer:
    call Advance
    jmp OPExit

OPWon:
    mov eax, gCur
    push DWORD PTR names[eax*4]     ; src
    PUSHOFF winBuf                  ; dest
    call _lstrcpyA@8
    PUSHOFF msgWon
    PUSHOFF winBuf
    call _lstrcatA@8
    SETMSG gMsg1, winBuf
    SETMSG gMsg2, msgAgain
    mov gState, ST_OVER

OPExit:
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 4
OnPick ENDP


; ---- OnKey(vk) ----
OnKey PROC
    push ebp
    mov ebp, esp
    mov eax, [ebp+8]

    cmp eax, 'Q'
    je OKQuit
    cmp eax, 1Bh                    ; Esc
    je OKQuit
    cmp gState, ST_OVER
    jne OKPlaying
    cmp eax, 'Y'
    jne OKNotY
    call NewGame
    jmp OKExit
OKNotY:
    cmp eax, 'N'
    je OKQuit
    jmp OKExit

OKPlaying:
    cmp eax, 20h                    ; Space
    je OKAction
    cmp eax, 0Dh                    ; Enter
    je OKAction
    sub eax, '1'                    ; keys 1-4 pick a token
    cmp eax, 3
    ja OKExit
    push eax
    call OnPick
    jmp OKExit

OKAction:
    cmp gState, ST_ROLL
    jne OKTryNext
    call OnRoll
    jmp OKExit
OKTryNext:
    call OnNext
    jmp OKExit

OKQuit:
    push gHwnd
    call _DestroyWindow@4

OKExit:
    pop ebp
    ret 4
OnKey ENDP


; ---- OnClick(x, y) ----
OnClick PROC
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    sub esp, 4                      ; [ebp-16] = nearest token index

    cmp gState, ST_PICK
    jne OCNotPick
    mov ebx, 7FFFFFFFh              ; best (smallest) squared distance
    xor edi, edi                    ; token 0..3
OCHit:
    mov esi, gCur
    shl esi, 2
    add esi, edi
    call TokenXY                    ; EAX = x, EDX = y
    sub eax, [ebp+8]
    sub edx, [ebp+12]
    imul eax, eax
    imul edx, edx
    add eax, edx
    cmp eax, ebx
    jge OCHitNext
    mov ebx, eax
    mov [ebp-16], edi
OCHitNext:
    inc edi
    cmp edi, 4
    jl OCHit
    cmp ebx, 324                    ; nearest token must be within radius 18
    jg OCButton
    push DWORD PTR [ebp-16]
    call OnPick
    jmp OCExit

OCNotPick:
    cmp gState, ST_NEXT             ; any click continues
    jne OCButton
    call OnNext
    jmp OCExit

OCButton:
    mov eax, [ebp+8]
    mov edx, [ebp+12]
    cmp eax, 640
    jl OCExit
    cmp eax, 830
    jg OCExit
    cmp edx, 200
    jl OCDice
    cmp edx, 240
    jg OCDice
    jmp OCAct
OCDice:                             ; clicking the dice also rolls
    cmp gState, ST_ROLL
    jne OCExit
    cmp edx, 95
    jl OCExit
    cmp edx, 185
    jg OCExit
OCAct:
    cmp gState, ST_ROLL
    jne OCNotRoll
    call OnRoll
    jmp OCExit
OCNotRoll:
    cmp gState, ST_OVER
    jne OCExit
    call NewGame

OCExit:
    lea esp, [ebp-12]
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8
OnClick ENDP


; ==========================================================
;                       DRAWING
; ==========================================================

; ---- TokenXY : ESI = token index 0..15  ->  EAX = x, EDX = y (pixels) ----
TokenXY PROC
    push ebx
    mov ebx, tokens[esi*4]          ; position
    cmp ebx, -1
    je TXHome
    cmp ebx, 52
    jge TXFinal

    mov eax, esi                    ; on the track
    shr eax, 2
    imul eax, 13
    add eax, ebx
    xor edx, edx
    mov ecx, 52
    div ecx                         ; edx = board square
    movzx eax, BYTE PTR trackX[edx]
    movzx edx, BYTE PTR trackY[edx]
    jmp TXOffset

TXFinal:
    mov eax, esi                    ; final path: index = player*5 + (pos-52)
    shr eax, 2
    imul eax, 5
    lea ecx, [ebx-52]
    add eax, ecx
    movzx edx, BYTE PTR colY[eax]
    movzx eax, BYTE PTR colX[eax]
    jmp TXOffset

TXHome:
    movzx eax, BYTE PTR homeX[esi]
    movzx edx, BYTE PTR homeY[esi]
    imul eax, CELL
    add eax, 30
    imul edx, CELL
    add edx, 30
    jmp TXDone

TXOffset:
    imul eax, CELL
    add eax, 30
    imul edx, CELL
    add edx, 30
    mov ecx, esi                    ; small offset so stacked tokens show
    and ecx, 1
    shl ecx, 3
    sub ecx, 4
    add eax, ecx
    mov ecx, esi
    shr ecx, 1
    and ecx, 1
    shl ecx, 3
    sub ecx, 4
    add edx, ecx
TXDone:
    pop ebx
    ret
TokenXY ENDP


; ---- FillRectC(l, t, r, b, color) ----
FillRectC PROC
    push ebp
    mov ebp, esp
    push ebx
    mov eax, [ebp+8]
    mov tmpRect, eax
    mov eax, [ebp+12]
    mov tmpRect+4, eax
    mov eax, [ebp+16]
    mov tmpRect+8, eax
    mov eax, [ebp+20]
    mov tmpRect+12, eax
    push DWORD PTR [ebp+24]
    call _CreateSolidBrush@4
    mov ebx, eax
    push ebx
    PUSHOFF tmpRect
    push gDC
    call _FillRect@12
    push ebx
    call _DeleteObject@4
    pop ebx
    pop ebp
    ret 20
FillRectC ENDP


; ---- Circle(cx, cy, r, fill, pen, penWidth) ----
Circle PROC
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push DWORD PTR [ebp+20]         ; fill colour
    call _CreateSolidBrush@4
    mov ebx, eax
    push DWORD PTR [ebp+24]         ; pen colour   (CreatePen(style, width, color))
    push DWORD PTR [ebp+28]         ; pen width
    push 0                          ; PS_SOLID
    call _CreatePen@12
    mov esi, eax
    push ebx
    push gDC
    call _SelectObject@8
    mov gOldBrush, eax
    push esi
    push gDC
    call _SelectObject@8
    mov gOldPen, eax

    mov eax, [ebp+12]               ; bottom = cy + r
    add eax, [ebp+16]
    push eax
    mov eax, [ebp+8]                ; right = cx + r
    add eax, [ebp+16]
    push eax
    mov eax, [ebp+12]               ; top = cy - r
    sub eax, [ebp+16]
    push eax
    mov eax, [ebp+8]                ; left = cx - r
    sub eax, [ebp+16]
    push eax
    push gDC
    call _Ellipse@20

    push gOldBrush
    push gDC
    call _SelectObject@8
    push gOldPen
    push gDC
    call _SelectObject@8
    push ebx
    call _DeleteObject@4
    push esi
    call _DeleteObject@4
    pop esi
    pop ebx
    pop ebp
    ret 24
Circle ENDP


; ---- Tri(x1,y1,x2,y2,x3,y3,color) ----
Tri PROC
    push ebp
    mov ebp, esp
    push ebx
    push esi
    mov eax, [ebp+8]
    mov triPts, eax
    mov eax, [ebp+12]
    mov triPts+4, eax
    mov eax, [ebp+16]
    mov triPts+8, eax
    mov eax, [ebp+20]
    mov triPts+12, eax
    mov eax, [ebp+24]
    mov triPts+16, eax
    mov eax, [ebp+28]
    mov triPts+20, eax
    push DWORD PTR [ebp+32]
    call _CreateSolidBrush@4
    mov ebx, eax
    push ebx
    push gDC
    call _SelectObject@8
    mov esi, eax
    push 3
    PUSHOFF triPts
    push gDC
    call _Polygon@12
    push esi
    push gDC
    call _SelectObject@8
    push ebx
    call _DeleteObject@4
    pop esi
    pop ebx
    pop ebp
    ret 28
Tri ENDP


; ---- TextAt(x, y, pString, color) ----
TextAt PROC
    push ebp
    mov ebp, esp
    push DWORD PTR [ebp+20]
    push gDC
    call _SetTextColor@8
    push DWORD PTR [ebp+16]
    call _lstrlenA@4
    push eax                        ; length
    push DWORD PTR [ebp+16]         ; string
    push DWORD PTR [ebp+12]         ; y
    push DWORD PTR [ebp+8]          ; x
    push gDC
    call _TextOutA@20
    pop ebp
    ret 16
TextAt ENDP


; ---- AppendNum(buffer, value) : append decimal number to a string ----
AppendNum PROC
    push ebp
    mov ebp, esp
    push ebx
    push edi
    push DWORD PTR [ebp+8]
    call _lstrlenA@4
    mov edi, [ebp+8]
    add edi, eax
    mov eax, [ebp+12]
    mov ebx, 10
    xor ecx, ecx
ANDiv:
    xor edx, edx
    div ebx
    add edx, '0'
    push edx
    inc ecx
    test eax, eax
    jnz ANDiv
ANOut:
    pop edx
    mov [edi], dl
    inc edi
    dec ecx
    jnz ANOut
    mov BYTE PTR [edi], 0
    pop edi
    pop ebx
    pop ebp
    ret 8
AppendNum ENDP


; ---- DrawBlock(player) : coloured corner with 4 token slots ----
DrawBlock PROC
    push ebp
    mov ebp, esp
    sub esp, 4
    push ebx
    push esi
    push edi
    mov esi, [ebp+8]
    movzx ebx, BYTE PTR blkX[esi]
    imul ebx, CELL
    add ebx, BX0
    movzx edi, BYTE PTR blkY[esi]
    imul edi, CELL
    add edi, BY0

    push DWORD PTR playerColor[esi*4]
    lea eax, [edi+240]
    push eax
    lea eax, [ebx+240]
    push eax
    push edi
    push ebx
    call FillRectC

    push COL_CELL
    lea eax, [edi+200]
    push eax
    lea eax, [ebx+200]
    push eax
    lea eax, [edi+40]
    push eax
    lea eax, [ebx+40]
    push eax
    call FillRectC

    mov DWORD PTR [ebp-4], 0
DBSlot:
    mov eax, esi
    shl eax, 2
    add eax, [ebp-4]
    movzx ecx, BYTE PTR homeY[eax]
    movzx eax, BYTE PTR homeX[eax]
    imul eax, CELL
    add eax, 30
    imul ecx, CELL
    add ecx, 30
    push 2
    push DWORD PTR playerColor[esi*4]
    push DWORD PTR playerLight[esi*4]
    push 19
    push ecx
    push eax
    call Circle
    inc DWORD PTR [ebp-4]
    cmp DWORD PTR [ebp-4], 4
    jl DBSlot

    pop edi
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret 4
DrawBlock ENDP


; ---- DrawTrack : the 52 track squares ----
DrawTrack PROC
    push ebx
    push esi
    push edi
    xor esi, esi
DTRLoop:
    movzx ebx, BYTE PTR trackX[esi]
    imul ebx, CELL
    add ebx, BX0
    movzx edi, BYTE PTR trackY[esi]
    imul edi, CELL
    add edi, BY0

    push COL_GRID
    lea eax, [edi+40]
    push eax
    lea eax, [ebx+40]
    push eax
    push edi
    push ebx
    call FillRectC

    mov eax, esi
    xor edx, edx
    mov ecx, 13
    div ecx                         ; eax = player, edx = square mod 13
    mov ecx, COL_CELL
    cmp edx, 0
    jne DTRNotStart
    mov ecx, playerColor[eax*4]     ; start squares in the player's colour
    jmp DTRFill
DTRNotStart:
    cmp edx, 8
    jne DTRFill
    mov ecx, COL_SAFE               ; star squares
DTRFill:
    push ecx
    lea eax, [edi+39]
    push eax
    lea eax, [ebx+39]
    push eax
    lea eax, [edi+1]
    push eax
    lea eax, [ebx+1]
    push eax
    call FillRectC

    mov eax, esi                    ; safe-square rings
    xor edx, edx
    mov ecx, 13
    div ecx
    cmp edx, 0
    je DTRStartMark
    cmp edx, 8
    jne DTRNext
    lea eax, [ebx+20]
    lea ecx, [edi+20]
    push 2
    push 00205080h
    push 0050BEFFh
    push 9
    push ecx
    push eax
    call Circle
    jmp DTRNext
DTRStartMark:
    mov edx, eax
    lea eax, [ebx+20]
    lea ecx, [edi+20]
    push 2
    push DWORD PTR playerColor[edx*4]
    push COL_WHITE
    push 8
    push ecx
    push eax
    call Circle
DTRNext:
    inc esi
    cmp esi, 52
    jl DTRLoop
    pop edi
    pop esi
    pop ebx
    ret
DrawTrack ENDP


; ---- DrawCols : the four coloured final paths ----
DrawCols PROC
    push ebx
    push esi
    push edi
    xor esi, esi
DCLoop:
    movzx ebx, BYTE PTR colX[esi]
    imul ebx, CELL
    add ebx, BX0
    movzx edi, BYTE PTR colY[esi]
    imul edi, CELL
    add edi, BY0

    push COL_GRID
    lea eax, [edi+40]
    push eax
    lea eax, [ebx+40]
    push eax
    push edi
    push ebx
    call FillRectC

    mov eax, esi
    xor edx, edx
    mov ecx, 5
    div ecx                         ; eax = player
    push DWORD PTR playerLight[eax*4]
    lea eax, [edi+39]
    push eax
    lea eax, [ebx+39]
    push eax
    lea eax, [edi+1]
    push eax
    lea eax, [ebx+1]
    push eax
    call FillRectC

    inc esi
    cmp esi, 20
    jl DCLoop
    pop edi
    pop esi
    pop ebx
    ret
DrawCols ENDP


; ---- DrawCenter : four triangles in the middle ----
DrawCenter PROC
    TRIANGLE 250,250,250,370,310,310,playerColor
    TRIANGLE 250,250,370,250,310,310,playerColor+4
    TRIANGLE 370,250,370,370,310,310,playerColor+8
    TRIANGLE 250,370,370,370,310,310,playerColor+12
    ret
DrawCenter ENDP


; ---- DrawTokens : all 16 tokens (halo around the movable ones) ----
DrawTokens PROC
    push ebp
    mov ebp, esp
    sub esp, 8
    push ebx
    push esi
    push edi
    push hFontSmall
    push gDC
    call _SelectObject@8
    xor edi, edi
DKLoop:
    mov esi, edi
    call TokenXY
    mov [ebp-4], eax                ; x
    mov [ebp-8], edx                ; y

    cmp gState, ST_PICK
    jne DKToken
    mov eax, edi
    shr eax, 2
    cmp eax, gCur
    jne DKToken
    mov ecx, edi
    and ecx, 3
    call IsLegal
    cmp eax, 0
    je DKToken
    push 1                          ; white halo = "you can move this one"
    push COL_WHITE
    push COL_WHITE
    push 19
    push DWORD PTR [ebp-8]
    push DWORD PTR [ebp-4]
    call Circle

DKToken:
    mov eax, edi
    shr eax, 2
    push 2
    push COL_DARK
    push DWORD PTR playerColor[eax*4]
    push 14
    push DWORD PTR [ebp-8]
    push DWORD PTR [ebp-4]
    call Circle

    mov ecx, edi
    and ecx, 3
    lea eax, digits[ecx*2]
    push COL_BLACK
    push eax
    mov eax, [ebp-8]
    sub eax, 10
    push eax
    mov eax, [ebp-4]
    sub eax, 4
    push eax
    call TextAt

    inc edi
    cmp edi, 16
    jl DKLoop
    pop edi
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret
DrawTokens ENDP


; ---- DrawDice : the dice face with pips ----
DrawDice PROC
    push ebp
    mov ebp, esp
    sub esp, 4
    push ebx
    push esi
    push edi
    FILL 648,93,742,187,COL_GRID
    FILL 650,95,740,185,COL_CELL
    mov eax, gDice
    mov esi, diceMask[eax*4]
    mov DWORD PTR [ebp-4], 0
DDLoop:
    mov ecx, [ebp-4]
    mov eax, 1
    shl eax, cl
    test esi, eax
    jz DDNext
    mov eax, [ebp-4]
    xor edx, edx
    mov ecx, 3
    div ecx                         ; eax = row, edx = col
    imul edx, 23
    add edx, 672
    imul eax, 23
    add eax, 117
    push 1
    push COL_DARK
    push COL_DARK
    push 8
    push eax
    push edx
    call Circle
DDNext:
    inc DWORD PTR [ebp-4]
    cmp DWORD PTR [ebp-4], 9
    jl DDLoop
    pop edi
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret
DrawDice ENDP


; ---- DrawPanel : turn, dice, button, messages, scoreboard ----
DrawPanel PROC
    push ebx
    push esi
    push edi

    push hFontBig
    push gDC
    call _SelectObject@8
    TXTS 640,8,txtTitle,COL_WHITE

    push hFontMed
    push gDC
    call _SelectObject@8
    TXTS 640,56,txtTurn,COL_GREY
    mov esi, gCur
    push DWORD PTR playerLight[esi*4]
    push DWORD PTR names[esi*4]
    push 56
    push 712
    call TextAt

    call DrawDice

    mov eax, playerColor[esi*4]     ; button
    cmp gState, ST_PICK
    jne DPBtn
    mov eax, COL_BTNOFF
DPBtn:
    FILL 640,200,830,240,eax
    mov eax, gState
    push COL_WHITE
    push DWORD PTR btnLabels[eax*4]
    push 208
    push 662
    call TextAt

    push hFontSmall
    push gDC
    call _SelectObject@8
    TXTV 640,254,gMsg1,COL_WHITE
    TXTV 640,278,gMsg2,COL_GOLD

    push hFontMed
    push gDC
    call _SelectObject@8
    TXTS 640,322,txtScore,COL_GREY
    push hFontSmall
    push gDC
    call _SelectObject@8

    xor esi, esi
DPScore:
    imul edi, esi, 32
    add edi, 360                    ; row y
    cmp esi, gCur
    jne DPNoMark
    push COL_GOLD                   ; marker bar for the player to move
    lea eax, [edi+20]
    push eax
    push 634
    push edi
    push 628
    call FillRectC
DPNoMark:
    push DWORD PTR playerColor[esi*4]
    lea eax, [edi+18]
    push eax
    push 658
    push edi
    push 640
    call FillRectC

    push DWORD PTR playerLight[esi*4]
    push DWORD PTR names[esi*4]
    lea eax, [edi-1]
    push eax
    push 666
    call TextAt

    PUSHOFF msgFin
    PUSHOFF numBuf
    call _lstrcpyA@8                ; (dest first on the stack = last pushed)
    mov eax, esi
    call CountDone
    push eax
    PUSHOFF numBuf
    call AppendNum
    PUSHOFF txtOf4
    PUSHOFF numBuf
    call _lstrcatA@8
    push COL_WHITE
    PUSHOFF numBuf
    lea eax, [edi-1]
    push eax
    push 770
    call TextAt

    inc esi
    cmp esi, 4
    jl DPScore

    PUSHOFF msgRollsTxt
    PUSHOFF numBuf
    call _lstrcpyA@8
    push gRolls
    PUSHOFF numBuf
    call AppendNum
    push COL_WHITE
    PUSHOFF numBuf
    push 500
    push 640
    call TextAt

    TXTS 640,540,txtLeg1,COL_GREY
    TXTS 640,564,txtLeg2,COL_GREY

    pop edi
    pop esi
    pop ebx
    ret
DrawPanel ENDP


; ---- Paint : double-buffered WM_PAINT ----
Paint PROC
    push ebp
    mov ebp, esp
    sub esp, 8
    push ebx
    push esi
    push edi

    PUSHOFF ps
    push gHwnd
    call _BeginPaint@8
    mov [ebp-4], eax                ; window DC
    push eax
    call _CreateCompatibleDC@4
    mov gDC, eax
    push CLIENT_H
    push CLIENT_W
    push DWORD PTR [ebp-4]
    call _CreateCompatibleBitmap@12
    mov [ebp-8], eax
    push eax
    push gDC
    call _SelectObject@8
    mov gOldBmp, eax

    push 1                          ; TRANSPARENT text background
    push gDC
    call _SetBkMode@8

    FILL 0,0,CLIENT_W,CLIENT_H,COL_BG

    xor esi, esi
PBlocks:
    push esi
    call DrawBlock
    inc esi
    cmp esi, 4
    jl PBlocks

    call DrawTrack
    call DrawCols
    call DrawCenter
    call DrawTokens
    call DrawPanel

    push 00CC0020h                  ; SRCCOPY
    push 0
    push 0
    push gDC
    push CLIENT_H
    push CLIENT_W
    push 0
    push 0
    push DWORD PTR [ebp-4]
    call _BitBlt@36

    push gOldBmp
    push gDC
    call _SelectObject@8
    push DWORD PTR [ebp-8]
    call _DeleteObject@4
    push gDC
    call _DeleteDC@4

    PUSHOFF ps
    push gHwnd
    call _EndPaint@8

    pop edi
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret
Paint ENDP

END
