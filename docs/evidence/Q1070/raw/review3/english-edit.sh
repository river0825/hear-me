#!/bin/bash
# Round 3: edits asked for on plain English text. One model call at a time.
export CFFIXED_USER_HOME="${HOME_DIR:?throwaway home folder}"
q() { echo "=== [$(printf '%s' "$1" | tr '\n' '~' | cut -c1-80)] <- $2"; .build/debug/HearMe --command "$1" --say "$2" 2>&1; }
E='The new release makes search faster and fixes the broken links on the pricing page.'
M='Hi team, the meeting moved to Thursday at three. The room is the same. Please read the notes before you come.'
q "$E" "改短一點"
q "$M" "改短一點"
q "$M" "語氣正式一點"
q "$M" "改寫得客氣一點"
q "$M" "幫我修文法"
q "$M" "加上一句謝謝"
q "$M" "make it shorter"
q "$E" "make it more formal"
q "$E" "把 faster 改成 quicker"
q "user logged in from new device" "改成大寫開頭"
q "The app is slow today." "用英文改寫得正式一點"
