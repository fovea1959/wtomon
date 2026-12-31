#!/bin/bash

cat smp.1 ieecvxit.s smp.2 > smp.jcl.nosave
../submit.sh smp.jcl.nosave
