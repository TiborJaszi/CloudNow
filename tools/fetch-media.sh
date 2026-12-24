#!/bin/bash
# Collects the test files that must not go to GitHub (Dolby's clips, a cut from an own film) and wraps
# everything for passthrough. Run once, and again when the generated streams change.
#
#   tools/fetch-media.sh STREAMS_FOLDER FILM.mkv START_SECONDS     → build/private/{dolby,bitstream}
set -euo pipefail
streams=$1 film=$2 start=$3
here=$(cd "$(dirname "$0")/.." && pwd)
out=$here/build/private raw=$here/build/raw
mkdir -p "$out/dolby" "$out/bitstream" "$raw"
dolby=https://ott.dolby.com/OnDelKits/DDP/Dolby_Digital_Plus_Online_Delivery_Kit_v1.5/Test_Signals/muxed_streams/MP4/Example
fate=https://fate-suite.ffmpeg.org/dts

ff() { ffmpeg -nostdin -hide_banner -loglevel error -y "$@"; }
get() { [ -s "$2" ] || curl -sfL -m 120 -o "$2" "$1"; }

clip() { # name, Dolby's file, seconds
  get "$dolby/$2.mp4" "$raw/$1.mp4"
  ff -i "$raw/$1.mp4" -t "$3" -c copy -movflags +faststart "$out/dolby/$1.mp4"
}
clip atmos-voice   Audio_ID_720p_50fps_h264_6ch_640kbps_ddp_joc          32
clip atmos-special Audio_ID_720p_50fps_h264_special_6ch_640kbps_ddp_joc  20
clip atmos-music   Audio_ID_720p_50fps_h264_HBR_6ch_1024kbps_ddp_joc     60
clip atmos-514     Audio_ID_720p_50fps_h264_514ch_448kbps_ddp            32
clip sync          AVSync_1280x720p_25fps_h264_6ch_640kbps_ddp_joc       20

wrap() { # name, input, options...: IEC 61937 bursts as 16-bit PCM, raw deflate
  local name=$1 input=$2; shift 2
  ff -i "$input" -map 0:a:0 -c copy "$@" -f spdif "$raw/$name.spdif"
  python3 -I -c 'import sys, zlib
z = zlib.compressobj(9, zlib.DEFLATED, -15)
data = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(z.compress(data) + z.flush())
print(sys.argv[3], len(data))' "$raw/$name.spdif" "$out/bitstream/$name.z" "$name"
}
for name in atmos-voice atmos-special atmos-music atmos-514; do wrap $name "$out/dolby/$name.mp4"; done
wrap ac351 "$streams/ac351.ac3"
wrap eac351 "$streams/eac351.eac3"
wrap dts51 "$streams/dts51.dts"
wrap truehd51 "$streams/truehd51.thd"

# Matroska rounds TrueHD times to 1 ms, which the muxer warns about for every frame.
ff -loglevel fatal -ss "$start" -i "$film" -t 25 -map 0:a:0 -c copy "$raw/film.thd"
wrap truehd-atmos "$raw/film.thd"

get $fate/master_audio_7.1_24bit.dts "$raw/dtshd71.dts"
wrap dtshd71 "$raw/dtshd71.dts" -dtshd_rate 768000
wrap dtshd71-compact "$raw/dtshd71.dts" -dtshd_rate 192000 -dtshd_fallback_time 0
get $fate/dtsx_7.1.4_24bit.dts "$raw/dtsx-frames.dts"
for _ in $(seq 700); do cat "$raw/dtsx-frames.dts"; done > "$raw/dtsx.dts"
wrap dtsx "$raw/dtsx.dts" -dtshd_rate 768000
du -sh "$out"
