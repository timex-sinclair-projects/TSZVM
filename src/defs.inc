; Addresses and constants shared by everything.
ZJT      equ 8000h              ; the core's jump table into the front end
        ifndef VMBASE
VMBASE   equ 9C00h
        endif
        ifndef CACHE
CACHE    equ 0C800h
        endif
CACHE_END equ 0EE00h
NLINES   equ (CACHE_END-CACHE)/512
ZTOP     equ 0FCFFh             ; the core stacks grow down from here
IMVEC    equ 0FDFDh
IMTAB    equ 0FE00h             ; 257 bytes of FDh
BOUNCE   equ 5800h              ; 2K between the display files
BOUNCE2  equ 6000h              ; the same for dock chunk 2 (it is on screen)

ALTBASE  equ 7800h
VARS     equ 7900h
MASKTAB  equ VARS               ; 256: address high byte -> chunk mask
ctag     equ VARS+100h          ; NLINES x 4: tag lo, tag hi, stamp lo, hi
linebuf  equ VARS+180h          ; 128: the line being typed
msgbuf   equ VARS+200h          ; 128: text from the TS-Pico
fname    equ VARS+280h          ; 64
cmdbuf   equ VARS+2C0h          ; 80
keyold   equ VARS+310h          ; 8 rows as last seen, 8 the time before
keyring  equ VARS+320h          ; 16
thdr     equ VARS+330h          ; 17: a tape header
STACKTOP equ 8000h

WINH     equ 24
WINW     equ 64

PHSR     equ 0F4h               ; chunk n from the dock: bit n
PSCLD    equ 0FFh               ; bit 7 EXROM instead of dock, 0-5 video
DEFMODE  equ 6                  ; 64 columns, black on white
P_DATA   equ 0Eh                ; TS-Pico
P_STAT   equ 0Fh

BK_TSPICO equ 0                 ; tpi:dock switches 64K SRAM pages
BK_PICOCART equ 1               ; write B0h+bank to dock FFFFh
