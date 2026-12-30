; ZXZVM's machine-independent core, converted by tools/convert.py.
        device NOSLOT64K
        include "defs.inc"
zjt     equ ZJT
vmbase  equ VMBASE
        include "vm.zsm"
        savebin "build/core.bin",VMBASE,$-VMBASE
        display "core ends at ",/H,$," of ",/H,CACHE
        assert $ <= CACHE
