#/bin/bash

P=wtomon

cc370 -c wtomon.c -Wa,-a=wtomon.lst
cc370 -c wtohndl.c -Wa,-a=wtohndl.lst
as370 wtoqsup.s -o wtoqsup.o -a=wtoqsup.lst

cc370 wtomon.o wtohndl.o wtoqsup.o \
	-o ${P} -flinker-output=xmit \
	-Wl,--blocksize,6144 \
	-Wl,-o,${P}.loadlib.nosave \
	-Wl,--name,${P} \
	-Wl,--ac,1 \
	-Wa,-a=listing.lst.nosave \


rc=$?

if (( rc != 0 )); then
    echo "Failed with exit code $rc"
    exit "$rc"
fi

upload-ld370.py --dsn sys2.linklib --xmit ${P}.loadlib.nosave.xmit --out ${P}_jcl.nosave
ncat --send-only -w1 localhost 33506 < ${P}_jcl.nosave
