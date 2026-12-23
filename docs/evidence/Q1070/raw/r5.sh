#!/bin/bash
# Every model case again after the last change, one model call at a time. HOME_DIR: throwaway home. $1: long | rest
R=docs/evidence/Q1070/raw
C=$R/review3/recheck
case "$1" in
long)
  bash $C/followup.sh cut > $R/r5-followup-cut.txt 2>&1
  bash $R/long.sh old > $R/r5-long-old.txt 2>&1
  bash $R/long.sh new > $R/r5-long-new.txt 2>&1
  bash $R/review3/long-own.sh aiPrompt > $R/r5-long-own.txt 2>&1
  bash $C/long2.sh aiPrompt > $R/r5-long2.txt 2>&1 ;;
rest)
  AUDIO=../hearme/docs/evidence bash $R/five-cases.sh > $R/r5-five-cases.txt 2>&1
  bash $R/cases.sh > $R/r5-cases.txt 2>&1
  bash $C/selections.sh code > $R/r5-sel-code.txt 2>&1
  bash $C/selections.sh plain > $R/r5-sel-plain.txt 2>&1
  bash $C/selections.sh remarks > $R/r5-sel-remarks.txt 2>&1
  bash $C/followup.sh who > $R/r5-sel-who.txt 2>&1
  bash $R/questions.sh ask1 > $R/r5-ask1.txt 2>&1
  bash $R/questions.sh ask2 > $R/r5-ask2.txt 2>&1
  bash $R/questions.sh edit > $R/r5-edit.txt 2>&1
  bash $R/review3/english-edit.sh > $R/r5-english-edit.txt 2>&1 ;;
esac
