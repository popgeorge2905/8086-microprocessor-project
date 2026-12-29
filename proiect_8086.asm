
; Microsistem 8086 - programe (NASM, imagine EPROM de 64 KB)

        cpu 8086
        bits 16
        org 0

; ---------- Adrese de port ----------
; S1: 0CF0H (pozitia 1) sau 0DF0H (pozitia 2)
; S2: 0D50H (pozitia 1) sau 0B50H (pozitia 2)
BAZA_51   equ 0CF0H
BAZA_55   equ 0D50H
D51       equ BAZA_51           ; 8251A date (A1 = 0)
C51       equ BAZA_51+2         ; 8251A comenzi/stare (A1 = 1)
PA        equ BAZA_55           ; 8255A Port A (DATA1..8)
PB        equ BAZA_55+2         ; 8255A Port B (PB0 = /STROBE)
PC        equ BAZA_55+4         ; 8255A Port C (PC0 = BUSY)
RCC       equ BAZA_55+6         ; 8255A registru de comanda
AFIS      equ 0E00H             ; rangurile 0..3: 0E00H, 0E02H, 0E04H, 0E06H
TAST_COL  equ 0E08H             ; scriere coloane tastatura
TAST_LIN  equ 0E0AH             ; citire linii tastatura
LED_L     equ 0E0CH             ; LED 0..7
LED_H     equ 0E0EH             ; LED 8..9

; ---------- Variabile in SRAM (segment 0) ----------
LED_IMG   equ 0400H             ; copia starii LED-urilor (1 = aprins)

; ---------- Program principal (demonstratie) ----------
start:  cli
        cld
        xor ax,ax
        mov ds,ax               ; DS = SS = 0000H (SRAM)
        mov ss,ax
        mov sp,8000H            ; varful stivei: sfarsitul celor 32 KB de SRAM
        mov word [LED_IMG],0
        mov al,0FFH             ; 0FFH = stinge LED-urile si afisajul (anod comun)
        mov dx,LED_L
        out dx,al
        mov dx,LED_H
        out dx,al
        mov cx,4
        mov dx,AFIS
sting:  out dx,al
        add dx,2                ; porturile sunt pare (+2)
        loop sting
        call INIT_8251
        call INIT_8255

bucla:  call SCAN_TAST          ; AL = 0 (nimic) sau 1..9
        or al,al
        jz seriala
        mov bl,0
        call AFIS_HEXA          ; afiseaza tasta pe rangul 0
        push ax
        mov bl,al
        dec bl                  ; tasta 1..9 -> LED 0..8
        mov al,1
        call LED                ; aprinde LED-ul corespunzator
        pop ax
        add al,'0'              ; converteste cifra in ASCII ('1'..'9')
        mov cl,al
        call TR_SER             ; trimite pe serial
        call TR_PAR             ; trimite pe paralel
elib:   call SCAN_TAST          ; asteapta eliberarea tastei
        or al,al
        jnz elib
seriala:
        mov dx,C51
        in al,dx
        test al,02H             ; RxRDY = 1 (a venit caracter pe serial)?
        jz bucla
        call REC_SER
        call TR_SER             ; ecou inapoi pe serial
        jmp bucla

; =============================================================
; INIT_8251 - programare 8251 (9600 bps, 8N2, factor x16)
; =============================================================
INIT_8251:
        push ax
        push cx
        push dx
        mov dx,C51
        xor al,al               ; 3 x 00H: aduce 8251A sigur in starea de comanda
        mov cx,3
i51:    out dx,al
        call PAUZA
        loop i51
        mov al,40H              ; reset intern (IR = 1)
        out dx,al
        call PAUZA
        mov al,0CEH             ; mod: 2 stop, fara paritate, 8 biti, x16
        out dx,al
        call PAUZA
        mov al,15H              ; comanda: sterge erori (ER), RxE, TxEN
        out dx,al
        pop dx
        pop cx
        pop ax
        ret

PAUZA:  push cx                 ; intarziere scurta intre scrierile in 8251A / STROBE
        mov cx,4
pz:     loop pz
        pop cx
        ret

; =============================================================
; INIT_8255 - mod 0: PA si PB iesire, PC inferior intrare (BUSY)
; =============================================================
INIT_8255:
        push ax
        push dx
        mov dx,RCC
        mov al,81H              ; 1000 0001b -> Mod 0, PA/PB iesiri, PC0..3 intrare
        out dx,al
        mov dx,PB
        mov al,01H              ; /STROBE = 1 (inactiv in repaus)
        out dx,al
        pop dx
        pop ax
        ret

; =============================================================
; TR_SER - emisie caracter pe serial (intrare: CL)
; =============================================================
TR_SER: push ax
        push dx
        mov dx,C51
ts1:    in al,dx
        test al,01H             ; asteapta TxRDY = 1 (emitator liber)
        jz ts1
        mov al,cl
        mov dx,D51
        out dx,al               ; trimite caracterul
        pop dx
        pop ax
        ret

; =============================================================
; REC_SER - receptie caracter pe serial (iesire: CL)
; =============================================================
REC_SER:
        push ax
        push dx
        mov dx,C51
rs1:    in al,dx
        test al,02H             ; asteapta RxRDY = 1 (caracter sosit)
        jz rs1
        test al,38H             ; erori PE, OE, FE?
        jz rs2
        mov al,15H              ; sterge erorile (ER = 1)
        out dx,al
rs2:    mov dx,D51
        in al,dx                ; citeste caracterul in CL
        mov cl,al
        pop dx
        pop ax
        ret

; =============================================================
; TR_PAR - emisie caracter pe paralel Centronics (intrare: CL)
; =============================================================
TR_PAR: push ax
        push dx
        mov dx,PC
tp1:    in al,dx
        test al,01H             ; asteapta BUSY = 0
        jnz tp1
        mov al,cl
        mov dx,PA
        out dx,al               ; pune caracterul pe DATA1..DATA8
        mov dx,PB
        mov al,00H              ; impuls /STROBE: 0 -> PAUZA -> 1
        out dx,al
        call PAUZA
        mov al,01H
        out dx,al
        pop dx
        pop ax
        ret

; =============================================================
; SCAN_TAST - scanare tastatura 3x3 cu filtrare 10 ms (iesire: AL)
; =============================================================
SCAN_TAST:
        push bx
        call CITESTE            ; prima citire
        mov bl,al
        or al,al
        jz st_gata
        call INTARZIERE         ; asteapta ~10 ms (debounce)
        call CITESTE            ; a doua citire
        cmp al,bl               ; accepta doar daca codul e stabil
        je st_gata
        xor al,al
st_gata:
        pop bx
        ret

CITESTE:
        push bx
        push cx
        push dx
        mov bl,0FEH             ; coloana 0 activa in 0 (apoi FDH, FBH)
        mov bh,1                ; codul primei taste din coloana
        mov cx,3
col:    mov al,bl
        mov dx,TAST_COL
        out dx,al               ; activeaza coloana curenta
        mov dx,TAST_LIN
        in al,dx                ; citeste liniile (0 = tasta apasata)
        test al,01H
        jz gasit                ; linia 0
        add bh,3
        test al,02H
        jz gasit                ; linia 1
        add bh,3
        test al,04H
        jz gasit                ; linia 2
        sub bh,5                ; trece la prima tasta din coloana urmatoare
        rol bl,1                ; muta 0-ul pe urmatoarea coloana
        loop col
        mov bh,0
gasit:  mov al,0FFH             ; dezactiveaza toate coloanele la iesire
        mov dx,TAST_COL
        out dx,al
        mov al,bh
        pop dx
        pop cx
        pop bx
        ret

INTARZIERE:
        push cx
        mov cx,2940             ; 2940 x 17 tacte la 5 MHz = ~10 ms
it1:    loop it1
        pop cx
        ret

; =============================================================
; LED - aprinde/stinge un LED (BL = 0..9, AL = 1 aprins / 0 stins)
; =============================================================
LED:    push ax
        push bx
        push cx
        push dx
        cmp bl,9                ; ignora BL > 9
        ja led_gata
        mov cl,bl
        mov bx,1
        shl bx,cl               ; construieste masca (1 << BL)
        or al,al
        jz led_stins
        or [LED_IMG],bx         ; aprinde bitul in copia din SRAM
        jmp led_scrie
led_stins:
        not bx
        and [LED_IMG],bx        ; stinge bitul in copia din SRAM
led_scrie:
        mov ax,[LED_IMG]
        not ax                  ; inverseaza bitii (hardware: 0 aprinde LED-ul)
        mov dx,LED_L
        out dx,al               ; scrie LED 0..7
        mov al,ah
        mov dx,LED_H
        out dx,al               ; scrie LED 8..9
led_gata:
        pop dx
        pop cx
        pop bx
        pop ax
        ret

; =============================================================
; AFIS_HEXA - afiseaza o cifra hexa pe un rang
; Intrari: AL = cifra (0..0FH), BL = rangul (0..3)
; Iesiri:  -
; =============================================================
AFIS_HEXA:
        push ax                 ; salveaza registrele pe stiva
        push bx
        push dx
        mov dl,bl               ; pune numarul rangului (0..3) in DL
        and dx,0003H            ; limiteaza rangul la 0..3 si face DH = 0
        shl dx,1                ; inmulteste cu 2 (porturile sunt pare: +0, +2, +4, +6)
        add dx,AFIS             ; aduna baza 0E00H -> adresa portului rangului ales
        and al,0FH              ; limiteaza cifra la 0..15 (0..0FH)
        mov bx,TAB7             ; incarca adresa de inceput a tabelei de coduri 7-segmente
        cs xlatb                ; AL = CS:[BX + AL] (citeste codul din EPROM, nu din SRAM)
        out dx,al               ; trimite codul segmentelor la registrul 74LS373 al rangului
        pop dx                  ; reface registrele
        pop bx
        pop ax
        ret                     ; revenire din subrutina

; coduri pentru anod comun (bit 0=a ... bit 6=g, bit 7=punct; 0=aprins, 1=stins)
TAB7:   db 0C0H,0F9H,0A4H,0B0H,099H,092H,082H,0F8H   ; 0, 1, 2, 3, 4, 5, 6, 7
        db 080H,090H,088H,083H,0C6H,0A1H,086H,08EH   ; 8, 9, A, b, C, d, E, F

; ---------- Vectorul de RESET (FFFF0H) ----------
        times 0FFF0H-($-$$) db 0FFH     ; umple EPROM-ul pana la FFF0H
        jmp 0F000H:start                ; la RESET (FFFF0H) sare la start
        times 10000H-($-$$) db 0FFH     ; completeaza imaginea exact la 64 KB
