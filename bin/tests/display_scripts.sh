#!/usr/bin/env bash
# Exercise backend selection and byte streams without a desktop or a webcam.
set -euo pipefail
bin=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp PATH=$tmp:$bin:$PATH log=$tmp/calls selection=$tmp/selection
unset DISPLAY WAYLAND_DISPLAY XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE

cat > "$tmp/backend" <<'EOF'
#!/usr/bin/env bash
name=${0##*/}
printf '%s\n' "$name $*" >> "$log"
case $name in
    wl-copy) cat > "$selection" ;;
    wl-paste) cat "$selection" ;;
    xclip) case " $* " in *' -o '*) cat "$selection" ;; *) cat > "$selection" ;; esac ;;
    hyprctl) echo '[{"name":"eDP-1"},{"name":"DP-1"}]' ;;
    xrandr) echo ' 1: +DP-1 1920/500x1080/300+1600+20  DP-1' ;;
    convert) [[ $2 != png:- ]] || cat -- "$1" ;;
    sudo) [[ $* == 'modprobe v4l2loopback video_nr=2' ]] ;;
esac
EOF
chmod +x "$tmp/backend"
for name in xclip wl-copy wl-paste wf-recorder ffmpeg sudo hyprctl xrandr hyprlock i3lock scrot convert; do
    ln -s backend "$tmp/$name"
done
expect_call() { grep -Fx -- "$*" "$log" >/dev/null || { echo "missing call: $*" >&2; exit 1; }; }

if clipboard paste > "$tmp/out" 2>/dev/null; then echo 'accepted a headless session' >&2; exit 1; fi
[[ ! -f $log ]]
export DISPLAY=:7
source "$bin/shell/utils"
printf '\211PNG\r\n\032\n\0\377\n' > "$tmp/input image"
for session in x11 wayland; do
    if [[ $session == wayland ]]; then export WAYLAND_DISPLAY=wayland-1; fi
    [[ $(display_session) == "$session" ]]
    clipic "$tmp/input image"
    clipout "$tmp/pasted image"
    cmp "$tmp/input image" "$tmp/pasted image.png"
    printf 'line 1\nline 2' > "$tmp/text"
    clipboard copy < "$tmp/text"
    clipboard paste > "$tmp/out"
    cmp "$tmp/text" "$tmp/out"
    "$bin/lock"
    "$bin/blurlock"
    if [[ $session == wayland ]]; then
        export HYPRLAND_INSTANCE_SIGNATURE=test
        expect_call 'wl-copy --type image/png'
        expect_call 'wl-paste --no-newline --type image/png'
        expect_call 'wl-paste --no-newline'
        expect_call 'hyprlock '
        if grep -Eq '^(scrot|xrandr|xclip|i3lock) ' "$log"; then exit 1; fi
    else
        expect_call 'xclip -selection clipboard -i -t image/png'
        expect_call 'xclip -selection clipboard -o -t image/png'
        expect_call 'xclip -selection clipboard -o'
        expect_call 'i3lock -e -n -i /tmp/screen.png'
    fi
    "$bin/ffscreen" 1 1280:720
    if [[ $session == wayland ]]; then
        expect_call 'wf-recorder --muxer=v4l2 --codec=rawvideo --pixel-format=yuv420p --framerate=60 --file=/dev/video2 -o DP-1 -F scale=1280:720'
    else
        expect_call 'ffmpeg -f x11grab -framerate 60 -video_size 1920x1080 -i :7+1600,20 -vf scale=1280:720 -vcodec rawvideo -pix_fmt yuv420p -f v4l2 /dev/video2'
    fi
    : > "$log"
done
unset WAYLAND_DISPLAY
export XDG_SESSION_TYPE=wayland
[[ $(display_session) == wayland ]]
echo 'Display script tests passed.'
