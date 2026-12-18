INCLUDE Irvine32.inc

; ==========================================================
; FOUR PLAYER LUDO - UPGRADED VERSION (MASM x86 + Irvine32)
;
; Same idea as before:
;   * One array "tokens" with 16 values (player*4 + token)
;   * -1 = home, 0-51 = track, 52-55 = final path, 56 = finished
;   * Start squares: player*13  ->  0, 13, 26, 39
;
; NEW IN THIS VERSION:
;   1. Each player has its own colour
;   2. 8 safe squares (4 starts + 4 stars at 8, 21, 34, 47)
;   3. Three sixes in a row = turn lost
;   4. Extra turn on a 6 ONLY if a token actually moved
;   5. Shows which tokens can move
;   6. Finished-token counter for every player
;   7. Winner screen (name + dice rolls), Play again (Y/N), Q = quit
; ==========================================================

.data

tokens          DWORD 16 DUP(-1)

currentPlayer   DWORD 0              ; 0..3
diceValue       DWORD 0
selectedToken   DWORD 0
newPosition     DWORD 0
boardSquare     DWORD 0
sixCount        DWORD 0              ; sixes rolled in a row
rollCount       DWORD 0              ; total dice rolls (for winner screen)
captured        DWORD 0              ; 1 if a capture happened this move

msgTitle    BYTE "========== FOUR PLAYER LUDO ==========",0
msgStatus   BYTE "TOKEN POSITIONS",0
msgTurn     BYTE "Turn: ",0
msgRoll     BYTE "Press any key to roll dice (Q = quit)...",0
msgDice     BYTE "Dice value: ",0
msgEligible BYTE "Tokens you can move: ",0
msgSelect   BYTE "Select token (1-4): ",0
msgInvalid  BYTE "Invalid move! Choose one of the tokens listed.",0
msgNoMove   BYTE "No token can move!",0
msgCapture  BYTE "Opponent token captured!",0
msgExtra    BYTE "You rolled a 6! Extra turn!",0
msgThreeSix BYTE "Three sixes in a row! Your turn is lost.",0
msgWinner   BYTE "========== GAME OVER ==========",0
msgWon      BYTE " WON THE GAME!",0
msgFinished BYTE "Tokens finished: 4/4",0
msgRolls    BYTE "Total dice rolls: ",0
msgAgain    BYTE "Play again? (Y/N): ",0
msgColon    BYTE ": ",0
msgHome     BYTE "HOME ",0
msgFinish   BYTE "DONE ",0
msgSpace    BYTE "  ",0
msgFinCount BYTE "  Finished: ",0
msgOf4      BYTE "/4",0

nameRed     BYTE "RED",0
nameGreen   BYTE "GREEN",0
nameYellow  BYTE "YELLOW",0
nameBlue    BYTE "BLUE",0

names       DWORD OFFSET nameRed, OFFSET nameGreen, OFFSET nameYellow, OFFSET nameBlue
colors      DWORD lightRed, lightGreen, yellow, lightBlue

.code

; ==========================================================
; MAIN  (one loop = one turn)
; ==========================================================
main PROC

    call Randomize

GameLoop:
    call Clrscr

    mov edx, OFFSET msgTitle
    call WriteString
    call Crlf
    call Crlf

    call ShowBoard

    ; ---- whose turn (in the player's colour) ----
    mov edx, OFFSET msgTurn
    call WriteString
    mov eax, currentPlayer
    call SetColorOf
    mov edx, names[eax*4]
    call WriteString
    call ResetColor
    call Crlf
    call Crlf

    ; ---- roll dice ----
    mov edx, OFFSET msgRoll
    call WriteString
    call ReadChar                   ; AL = key pressed
    cmp al, 'Q'
    je QuitGame
    cmp al, 'q'
    je QuitGame
    call Crlf

    mov eax, 6
    call RandomRange
    inc eax
    mov diceValue, eax
    inc rollCount

    mov edx, OFFSET msgDice
    call WriteString
    mov eax, diceValue
    call WriteDec
    call Crlf

    ; ---- three sixes in a row rule ----
    cmp diceValue, 6
    je CountSix
    mov sixCount, 0                 ; not a six -> reset the counter
    jmp SixDone

CountSix:
    inc sixCount
    cmp sixCount, 3
    jne SixDone
    mov edx, OFFSET msgThreeSix     ; third six -> turn lost
    call WriteString
    call Crlf
    call WaitMsg
    jmp NextPlayer

SixDone:
    ; ---- can any token move? ----
    call CanMove                    ; eax = 1 / 0
    cmp eax, 0
    jne AskToken

    mov edx, OFFSET msgNoMove
    call WriteString
    call Crlf
    call WaitMsg
    jmp NextPlayer                  ; no move = no extra turn

    ; ---- ask which token to move ----
AskToken:
    call ShowEligible               ; prints e.g. "Tokens you can move: 1 3"
    mov edx, OFFSET msgSelect
    call WriteString
    call ReadInt

    cmp eax, 1
    jl BadMove
    cmp eax, 4
    jg BadMove

    dec eax
    mov selectedToken, eax

    mov esi, currentPlayer
    shl esi, 2
    add esi, selectedToken          ; esi = index in array

    mov ebx, tokens[esi*4]

    cmp ebx, -1
    je FromHome

    add ebx, diceValue
    cmp ebx, 56
    jg BadMove
    mov newPosition, ebx
    jmp DoMove

FromHome:
    cmp diceValue, 6
    jne BadMove
    mov newPosition, 0

    ; ---- move the token ----
DoMove:
    mov eax, newPosition
    mov tokens[esi*4], eax

    cmp newPosition, 52             ; final path: no capture
    jge CheckWin

    ; board square = (player*13 + newPosition) mod 52
    mov eax, currentPlayer
    imul eax, 13
    add eax, newPosition
    mov edx, 0
    mov ebx, 52
    div ebx
    mov boardSquare, edx

    ; safe squares: square mod 13 is 0 (starts) or 8 (stars)
    mov eax, boardSquare
    mov edx, 0
    mov ebx, 13
    div ebx                         ; edx = square mod 13
    cmp edx, 0
    je CheckWin
    cmp edx, 8
    je CheckWin

    mov captured, 0
    call CheckCapture
    cmp captured, 0
    je CheckWin
    call WaitMsg                    ; let the player read the capture message
    jmp CheckWin

BadMove:
    mov edx, OFFSET msgInvalid
    call WriteString
    call Crlf
    jmp AskToken

    ; ---- did the current player win? ----
CheckWin:
    mov ecx, 0
    mov ebx, 0
WinLoop:
    mov esi, currentPlayer
    shl esi, 2
    add esi, ecx
    cmp tokens[esi*4], 56
    jne WinNext
    inc ebx
WinNext:
    inc ecx
    cmp ecx, 4
    jl WinLoop

    cmp ebx, 4
    je GameWon

    ; ---- end of a turn where a token moved ----
TurnEnd:
    cmp diceValue, 6
    jne NextPlayer

    mov edx, OFFSET msgExtra
    call WriteString
    call Crlf
    call WaitMsg
    jmp GameLoop                    ; same player again

NextPlayer:
    mov sixCount, 0
    inc currentPlayer
    cmp currentPlayer, 4
    jl GameLoop
    mov currentPlayer, 0
    jmp GameLoop

    ; ---- winner screen ----
GameWon:
    call Clrscr
    mov edx, OFFSET msgWinner
    call WriteString
    call Crlf
    call Crlf

    mov eax, currentPlayer
    call SetColorOf
    mov edx, names[eax*4]
    call WriteString
    mov edx, OFFSET msgWon
    call WriteString
    call ResetColor
    call Crlf
    call Crlf

    mov edx, OFFSET msgFinished
    call WriteString
    call Crlf
    mov edx, OFFSET msgRolls
    call WriteString
    mov eax, rollCount
    call WriteDec
    call Crlf
    call Crlf

    mov edx, OFFSET msgAgain
    call WriteString
    call ReadChar
    cmp al, 'Y'
    je Restart
    cmp al, 'y'
    je Restart

QuitGame:
    exit

    ; ---- restart: reset everything ----
Restart:
    mov esi, 0
ResetLoop:
    mov tokens[esi*4], -1
    inc esi
    cmp esi, 16
    jl ResetLoop

    mov currentPlayer, 0
    mov sixCount, 0
    mov rollCount, 0
    jmp GameLoop

main ENDP


; ==========================================================
; SetColorOf : in EAX = player (0..3), sets that player's colour
; ==========================================================
SetColorOf PROC USES eax
    mov eax, colors[eax*4]
    call SetTextColor
    ret
SetColorOf ENDP


; ==========================================================
; ResetColor : back to white on black
; ==========================================================
ResetColor PROC USES eax
    mov eax, white + (black * 16)
    call SetTextColor
    ret
ResetColor ENDP


; ==========================================================
; IsLegal : in  ECX = token 0..3 of the current player
;           out EAX = 1 if that token can move with diceValue, else 0
; ==========================================================
IsLegal PROC USES ebx esi

    mov esi, currentPlayer
    shl esi, 2
    add esi, ecx
    mov ebx, tokens[esi*4]

    cmp ebx, -1
    je ILHome

    add ebx, diceValue              ; on board: legal if result <= 56
    cmp ebx, 56
    jle ILYes
    mov eax, 0
    ret

ILHome:
    cmp diceValue, 6                ; at home: legal only with a 6
    je ILYes
    mov eax, 0
    ret

ILYes:
    mov eax, 1
    ret

IsLegal ENDP


; ==========================================================
; CanMove : EAX = 1 if ANY token of the current player can move
; ==========================================================
CanMove PROC USES ecx

    mov ecx, 0
CMLoop:
    call IsLegal
    cmp eax, 1
    je CMDone                       ; found one (EAX is already 1)
    inc ecx
    cmp ecx, 4
    jl CMLoop
    mov eax, 0                      ; none found

CMDone:
    ret

CanMove ENDP


; ==========================================================
; ShowEligible : prints the numbers (1-4) of tokens that can move
; ==========================================================
ShowEligible PROC USES eax ecx edx

    mov edx, OFFSET msgEligible
    call WriteString

    mov ecx, 0
SELoop:
    call IsLegal
    cmp eax, 0
    je SENext
    mov eax, ecx
    inc eax                         ; token number 1-4
    call WriteDec
    mov edx, OFFSET msgSpace
    call WriteString
SENext:
    inc ecx
    cmp ecx, 4
    jl SELoop

    call Crlf
    ret

ShowEligible ENDP


; ==========================================================
; CheckCapture : send opponent tokens on "boardSquare" home
;                sets captured = 1 if any was sent home
; ==========================================================
CheckCapture PROC USES eax ebx ecx edx

    mov ecx, 0                      ; token 0..15
CapLoop:
    mov eax, ecx
    shr eax, 2                      ; owner = ecx / 4
    cmp eax, currentPlayer
    je CapNext                      ; skip own tokens

    mov ebx, tokens[ecx*4]
    cmp ebx, 0
    jl CapNext                      ; at home
    cmp ebx, 52
    jge CapNext                     ; final path / finished

    imul eax, 13
    add eax, ebx
    mov edx, 0
    mov ebx, 52
    div ebx                         ; edx = opponent's board square

    cmp edx, boardSquare
    jne CapNext

    mov tokens[ecx*4], -1           ; back home
    mov captured, 1
    mov edx, OFFSET msgCapture
    call WriteString
    call Crlf

CapNext:
    inc ecx
    cmp ecx, 16
    jl CapLoop

    ret

CheckCapture ENDP


; ==========================================================
; ShowBoard : every player's 4 tokens in their colour,
;             plus a finished-token counter
; ==========================================================
ShowBoard PROC USES eax ebx ecx edx esi edi

    mov edx, OFFSET msgStatus
    call WriteString
    call Crlf

    mov ebx, 0                      ; ebx = player 0..3
PlayerLoop:
    mov eax, ebx
    call SetColorOf                 ; player's colour
    mov edx, names[eax*4]
    call WriteString
    mov edx, OFFSET msgColon
    call WriteString

    mov edi, 0                      ; edi = finished tokens of this player
    mov ecx, 0                      ; ecx = token 0..3
TokenLoop:
    mov esi, ebx
    shl esi, 2
    add esi, ecx
    mov eax, tokens[esi*4]

    cmp eax, -1
    je ShowHome
    cmp eax, 56
    je ShowDone

    call WriteDec
    jmp ShowNext

ShowHome:
    mov edx, OFFSET msgHome
    call WriteString
    jmp ShowNext

ShowDone:
    inc edi                         ; count finished token
    mov edx, OFFSET msgFinish
    call WriteString

ShowNext:
    mov edx, OFFSET msgSpace
    call WriteString
    inc ecx
    cmp ecx, 4
    jl TokenLoop

    mov edx, OFFSET msgFinCount     ; "  Finished: n/4"
    call WriteString
    mov eax, edi
    call WriteDec
    mov edx, OFFSET msgOf4
    call WriteString
    call Crlf

    inc ebx
    cmp ebx, 4
    jl PlayerLoop

    call ResetColor
    call Crlf
    ret

ShowBoard ENDP
END main