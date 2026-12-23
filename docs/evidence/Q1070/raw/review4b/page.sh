#!/bin/bash
# Page check at 390 and 1280. $1: folder of the page, $2: output folder.
S=hearme-r4b
B="agent-browser --session $S"
size() {
$B set viewport "$1" 900
$B open "file://$2/index.html"
$B wait 1500
$B eval "JSON.stringify({w:innerWidth,scrollW:document.documentElement.scrollWidth,bodyW:document.body.scrollWidth,over:[...document.querySelectorAll('body *')].filter(e=>e.getBoundingClientRect().right>innerWidth+1).map(e=>e.tagName),img:[...document.images].map(i=>[i.getAttribute('src'),i.naturalWidth,Math.round(i.getBoundingClientRect().width)])})"
$B screenshot --full "$3/page-$1.png"
}
size 390 "$1" "$2"
size 1280 "$1" "$2"
$B close
