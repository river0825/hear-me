#!/bin/bash
# Round 3 recheck: every script of round 3 again, plus the earlier rounds' lists. One model call at a time.
# $1: a (selections) | b (questions of rounds 1 and 2) | c (long dictations)
R=docs/evidence/Q1070/raw
O=$R/review3/recheck
# ask18-r3.sh has last round's home written into it.
case "$1" in
a) bash $R/review3/code-kinds.sh > $O/old-code-kinds.txt 2>&1
   bash $R/review3/command-remarks.sh > $O/old-command-remarks.txt 2>&1
   bash $R/review3/ask-own.sh code > $O/old-own-code.txt 2>&1
   bash $R/review3/ask-own.sh ask > $O/old-own-ask.txt 2>&1
   bash $R/review3/ask-own.sh text > $O/old-own-text.txt 2>&1
   bash $R/review3/english-edit.sh > $O/old-english-edit.txt 2>&1
   bash $R/review3/text-more.sh > $O/old-text-more.txt 2>&1 ;;
b) bash $R/review3/ask18-r3.sh > $O/old-ask18.txt 2>&1
   bash $R/questions.sh ask1 > $O/old-ask12.txt 2>&1
   bash $R/questions.sh ask2 > $O/old-ask7.txt 2>&1
   bash $R/questions.sh edit > $O/old-edit10.txt 2>&1 ;;
c) bash $R/long.sh old > $O/old-long14.txt 2>&1
   bash $R/long.sh new > $O/old-long5.txt 2>&1
   bash $R/review3/long-own.sh aiPrompt > $O/old-long-own.txt 2>&1 ;;
d) bash $R/review3/repeat.sh > $O/old-repeat.txt 2>&1 ;;
esac
