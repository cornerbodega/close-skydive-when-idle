#!/bin/bash
# The countdown follows the helper's samples. Only a matched exit cues the finale.
frame_rows=0
wide=false
sky='' gold='' normal=''
if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then
    size=$(stty size 2>/dev/null </dev/tty || echo '0 0')
    if (( ${size% *} >= 18 && ${size#* } >= 62 )); then wide=true; fi
    if [[ -z ${NO_COLOR+x} ]]; then
        sky=$'\033[1;96m'
        gold=$'\033[1;93m'
        normal=$'\033[0m'
    fi
fi

clear_frame() {
    if ((frame_rows)); then
        printf '\033[%dA\r\033[J' "$frame_rows"
        frame_rows=0
    fi
}

draw_sky() {
    local message=$1 left=$2 total=$3 elapsed=$4 y drop=0 icon label digit=()
    local chute=('    .-^^^-.    ' '  .'\'' / | \ '\''.  ' ' /_./__|__\._\ ' '   \   |   /   ' '     \ O /     ' '       |       ' '      / \      ')
    label=$message
    if [[ $left =~ ^[0-9]+$ && $total =~ ^[1-9][0-9]*$ ]]; then
        drop=$((5 - left / ((total - 1) / 5 + 1)))
        if [[ $left == "$total" ]]; then drop=0; fi
        label="T-$(printf '%02d' "$left")s   /   DESCENDING"
        case $left in
            3) digit=('#####' '    #' ' ####' '    #' '#####') ;;
            2) digit=('#####' '    #' '#####' '#    ' '#####') ;;
            1) digit=('  #  ' ' ##  ' '  #  ' '  #  ' '#####') ;;
        esac
        if [[ $message == 'Speech detected'* ]]; then
            label="VOICE DETECTED   /   RESET"
            digit=()
        fi
    elif [[ $message == requestSent || $message == 'Awaiting normal exit'* ]]; then
        drop=5
        label='WAITING FOR TOUCHDOWN'
    elif [[ $message == 'Checking speech'* ]]; then
        drop=5
        label='FINAL APPROACH'
    fi
    clear_frame
    if $wide; then
        for ((y=0; y<12; y++)); do
            icon=''
            if ((y >= drop && y < drop + 7)); then icon=${chute[y-drop]}; fi
            printf '  %s%-15s%s  |' "$sky" "$icon" "$normal"
            if [[ -n ${digit[0]:-} ]]; then
                if ((y >= 2 && y <= 6)); then printf '          %s%s%s' "$gold" "${digit[y-2]}" "$normal"; fi
                if ((y == 8)); then printf '      FINAL APPROACH'; fi
                if ((y == 10)); then printf '        +%ss elapsed' "$elapsed"; fi
            else
                case $y in
                    3) printf '   S K Y D I V E' ;;
                    5) printf '   %s%.36s%s' "$gold" "$label" "$normal" ;;
                    7) printf '   +%ss elapsed' "$elapsed" ;;
                esac
            fi
            printf '\n'
        done
        printf '====================+=====================================\n'
        frame_rows=13
    else
        printf '[%ss] %s\n' "$elapsed" "$label"
    fi
}

touchdown() {
    clear_frame
    printf '\n%s' "$gold"
    cat <<'ART'
  L       AAA   N   N  DDDD   EEEEE  DDDD    !
  L      A   A  NN  N  D   D  E      D   D   !
  L      AAAAA  N N N  D   D  EEEE   D   D   !
  L      A   A  N  NN  D   D  E      D   D
  LLLLL  A   A  N   N  DDDD   EEEEE  DDDD    *
ART
    printf '%s\n' "$normal"
    printf '  Skydive closed.  %s0 clicks.%s\n\n' "$sky" "$normal"
    printf "  We didn't get into AI to click stop buttons.\n"
}
