#!/bin/zsh
set -eu

# Remove Wine components that the 64-bit Flydigi engine does not load.
# PASS list was verified empirically against a copy of this Wine tree.

if (( $# == 0 )); then
  root="$HOME/Library/Application Support/FlydigiMac/Wine"
else
  root="$1"
fi

if [[ -z "${root}" || "${root}" == "/" ]]; then
  print -u2 -- "prune-wine: refusing empty or / Wine root"
  exit 1
fi

if [[ "${root}" != /* ]]; then
  print -u2 -- "prune-wine: Wine root must be an absolute path"
  exit 1
fi

root="${root:A}"

if [[ -z "${root}" || "${root}" == "/" ]]; then
  print -u2 -- "prune-wine: refusing empty or / Wine root"
  exit 1
fi

if [[ ! -x "${root}/bin/wine" ]]; then
  print -u2 -- "prune-wine: ${root} does not contain bin/wine"
  exit 1
fi

# Never touch the CoreAudio loopback modules, even if a future list changes.
PROTECTED=(
  "lib/wine/x86_64-unix/winecoreaudio.so"
  "lib/wine/x86_64-unix/coreaudio-original.so"
)

# Explicit PASS list from incremental boot + audio verification.
PRUNE_PATHS=(
  "share/wine/mono"
  "share/wine/gecko"
  "lib/wine/i386-windows"
  "lib/gstreamer-1.0"
  "share/man"
  "lib/libx265.215.dylib"
  "lib/libavcodec.61.dylib"
  "lib/libavformat.61.dylib"
  "lib/libavfilter.10.dylib"
  "lib/libaom.3.dylib"
  "lib/libSvtAv1Enc.2.dylib"
  "lib/librsvg-2.2.dylib"
  "lib/libOpenEXR-3_2.31.dylib"
  "lib/libgstaasink.dylib"
  "lib/libgstaccurip.dylib"
  "lib/libgstadaptivedemux-1.0.0.dylib"
  "lib/libgstadaptivedemux2.dylib"
  "lib/libgstadder.dylib"
  "lib/libgstadpcmdec.dylib"
  "lib/libgstadpcmenc.dylib"
  "lib/libgstaes.dylib"
  "lib/libgstaiff.dylib"
  "lib/libgstalaw.dylib"
  "lib/libgstallocators-1.0.0.dylib"
  "lib/libgstalpha.dylib"
  "lib/libgstalphacolor.dylib"
  "lib/libgstamrnb.dylib"
  "lib/libgstamrwbdec.dylib"
  "lib/libgstanalytics-1.0.0.dylib"
  "lib/libgstanalyticsoverlay.dylib"
  "lib/libgstaom.dylib"
  "lib/libgstapetag.dylib"
  "lib/libgstapp-1.0.0.dylib"
  "lib/libgstapp.dylib"
  "lib/libgstapplemedia.dylib"
  "lib/libgstasfmux.dylib"
  "lib/libgstassrender.dylib"
  "lib/libgstaudio-1.0.0.dylib"
  "lib/libgstaudiobuffersplit.dylib"
  "lib/libgstaudioconvert.dylib"
  "lib/libgstaudiofx.dylib"
  "lib/libgstaudiofxbad.dylib"
  "lib/libgstaudiolatency.dylib"
  "lib/libgstaudiomixer.dylib"
  "lib/libgstaudiomixmatrix.dylib"
  "lib/libgstaudioparsers.dylib"
  "lib/libgstaudiorate.dylib"
  "lib/libgstaudioresample.dylib"
  "lib/libgstaudiotestsrc.dylib"
  "lib/libgstaudiovisualizers.dylib"
  "lib/libgstauparse.dylib"
  "lib/libgstautoconvert.dylib"
  "lib/libgstautodetect.dylib"
  "lib/libgstavi.dylib"
  "lib/libgstbadaudio-1.0.0.dylib"
  "lib/libgstbase-1.0.0.dylib"
  "lib/libgstbasecamerabinsrc-1.0.0.dylib"
  "lib/libgstbasedebug.dylib"
  "lib/libgstbayer.dylib"
  "lib/libgstbs2b.dylib"
  "lib/libgstbz2.dylib"
  "lib/libgstcacasink.dylib"
  "lib/libgstcairo.dylib"
  "lib/libgstcamerabin.dylib"
  "lib/libgstclosedcaption.dylib"
  "lib/libgstcodec2json.dylib"
  "lib/libgstcodecalpha.dylib"
  "lib/libgstcodecparsers-1.0.0.dylib"
  "lib/libgstcodecs-1.0.0.dylib"
  "lib/libgstcodectimestamper.dylib"
  "lib/libgstcoloreffects.dylib"
  "lib/libgstcolormanagement.dylib"
  "lib/libgstcompositor.dylib"
  "lib/libgstcontroller-1.0.0.dylib"
  "lib/libgstcoreelements.dylib"
  "lib/libgstcoretracers.dylib"
  "lib/libgstcurl.dylib"
  "lib/libgstcutter.dylib"
  "lib/libgstdash.dylib"
  "lib/libgstdc1394.dylib"
  "lib/libgstde265.dylib"
  "lib/libgstdebug.dylib"
  "lib/libgstdebugutilsbad.dylib"
  "lib/libgstdecklink.dylib"
  "lib/libgstdeinterlace.dylib"
  "lib/libgstdsd.dylib"
  "lib/libgstdtls.dylib"
  "lib/libgstdtmf.dylib"
  "lib/libgstdv.dylib"
  "lib/libgstdvbsubenc.dylib"
  "lib/libgstdvbsuboverlay.dylib"
  "lib/libgstdvdspu.dylib"
  "lib/libgsteffectv.dylib"
  "lib/libgstencoding.dylib"
  "lib/libgstequalizer.dylib"
  "lib/libgstfaad.dylib"
  "lib/libgstfaceoverlay.dylib"
  "lib/libgstfdkaac.dylib"
  "lib/libgstfestival.dylib"
  "lib/libgstfft-1.0.0.dylib"
  "lib/libgstfieldanalysis.dylib"
  "lib/libgstflac.dylib"
  "lib/libgstfluidsynthmidi.dylib"
  "lib/libgstflv.dylib"
  "lib/libgstflxdec.dylib"
  "lib/libgstfreeverb.dylib"
  "lib/libgstfrei0r.dylib"
  "lib/libgstgaudieffects.dylib"
  "lib/libgstgdkpixbuf.dylib"
  "lib/libgstgdp.dylib"
  "lib/libgstgeometrictransform.dylib"
  "lib/libgstgio.dylib"
  "lib/libgstgl-1.0.0.dylib"
  "lib/libgstgme.dylib"
  "lib/libgstgoom.dylib"
  "lib/libgstgoom2k1.dylib"
  "lib/libgstgsm.dylib"
  "lib/libgsthls.dylib"
  "lib/libgsticydemux.dylib"
  "lib/libgstid3demux.dylib"
  "lib/libgstid3tag.dylib"
  "lib/libgstimagefreeze.dylib"
  "lib/libgstinsertbin-1.0.0.dylib"
  "lib/libgstinsertbin.dylib"
  "lib/libgstinter.dylib"
  "lib/libgstinterlace.dylib"
  "lib/libgstinterleave.dylib"
  "lib/libgstipcpipeline.dylib"
  "lib/libgstisac.dylib"
  "lib/libgstisoff-1.0.0.dylib"
  "lib/libgstisomp4.dylib"
  "lib/libgstivfparse.dylib"
  "lib/libgstivorbisdec.dylib"
  "lib/libgstivtc.dylib"
  "lib/libgstjack.dylib"
  "lib/libgstjp2kdecimator.dylib"
  "lib/libgstjpeg.dylib"
  "lib/libgstjpegformat.dylib"
  "lib/libgstlame.dylib"
  "lib/libgstlc3.dylib"
  "lib/libgstldac.dylib"
  "lib/libgstlegacyrawparse.dylib"
  "lib/libgstlevel.dylib"
  "lib/libgstlibav.dylib"
  "lib/libgstmatroska.dylib"
  "lib/libgstmidi.dylib"
  "lib/libgstmodplug.dylib"
  "lib/libgstmonoscope.dylib"
  "lib/libgstmpeg2enc.dylib"
  "lib/libgstmpegpsdemux.dylib"
  "lib/libgstmpegpsmux.dylib"
  "lib/libgstmpegts-1.0.0.dylib"
  "lib/libgstmpegtsdemux.dylib"
  "lib/libgstmpegtsmux.dylib"
  "lib/libgstmpg123.dylib"
  "lib/libgstmplex.dylib"
  "lib/libgstmse-1.0.0.dylib"
  "lib/libgstmse.dylib"
  "lib/libgstmulaw.dylib"
  "lib/libgstmultifile.dylib"
  "lib/libgstmultipart.dylib"
  "lib/libgstmxf.dylib"
  "lib/libgstnavigationtest.dylib"
  "lib/libgstneonhttpsrc.dylib"
  "lib/libgstnet-1.0.0.dylib"
  "lib/libgstnetsim.dylib"
  "lib/libgstogg.dylib"
  "lib/libgstopenal.dylib"
  "lib/libgstopenaptx.dylib"
  "lib/libgstopenexr.dylib"
  "lib/libgstopengl.dylib"
  "lib/libgstopenh264.dylib"
  "lib/libgstopenjpeg.dylib"
  "lib/libgstopenmpt.dylib"
  "lib/libgstopus.dylib"
  "lib/libgstopusparse.dylib"
  "lib/libgstosxaudio.dylib"
  "lib/libgstosxvideo.dylib"
  "lib/libgstoverlaycomposition.dylib"
  "lib/libgstpango.dylib"
  "lib/libgstpbtypes.dylib"
  "lib/libgstpbutils-1.0.0.dylib"
  "lib/libgstpcapparse.dylib"
  "lib/libgstphotography-1.0.0.dylib"
  "lib/libgstplayback.dylib"
  "lib/libgstpng.dylib"
  "lib/libgstpnm.dylib"
  "lib/libgstproxy.dylib"
  "lib/libgstqroverlay.dylib"
  "lib/libgstrawparse.dylib"
  "lib/libgstreamer-1.0.0.dylib"
  "lib/libgstremovesilence.dylib"
  "lib/libgstreplaygain.dylib"
  "lib/libgstresindvd.dylib"
  "lib/libgstrfbsrc.dylib"
  "lib/libgstriff-1.0.0.dylib"
  "lib/libgstrist.dylib"
  "lib/libgstrsvg.dylib"
  "lib/libgstrtmp.dylib"
  "lib/libgstrtmp2.dylib"
  "lib/libgstrtp-1.0.0.dylib"
  "lib/libgstrtp.dylib"
  "lib/libgstrtpmanager.dylib"
  "lib/libgstrtpmanagerbad.dylib"
  "lib/libgstrtponvif.dylib"
  "lib/libgstrtsp-1.0.0.dylib"
  "lib/libgstrtsp.dylib"
  "lib/libgstsctp-1.0.0.dylib"
  "lib/libgstsctp.dylib"
  "lib/libgstsdp-1.0.0.dylib"
  "lib/libgstsdpelem.dylib"
  "lib/libgstsegmentclip.dylib"
  "lib/libgstshapewipe.dylib"
  "lib/libgstshm.dylib"
  "lib/libgstshout2.dylib"
  "lib/libgstsiren.dylib"
  "lib/libgstsmooth.dylib"
  "lib/libgstsmoothstreaming.dylib"
  "lib/libgstsmpte.dylib"
  "lib/libgstsndfile.dylib"
  "lib/libgstsoundtouch.dylib"
  "lib/libgstsoup.dylib"
  "lib/libgstspectrum.dylib"
  "lib/libgstspeed.dylib"
  "lib/libgstspeex.dylib"
  "lib/libgstsrt.dylib"
  "lib/libgstsrtp.dylib"
  "lib/libgstsubenc.dylib"
  "lib/libgstsubparse.dylib"
  "lib/libgstsvtav1.dylib"
  "lib/libgstswitchbin.dylib"
  "lib/libgsttag-1.0.0.dylib"
  "lib/libgsttaglib.dylib"
  "lib/libgsttcp.dylib"
  "lib/libgsttensordecoders.dylib"
  "lib/libgsttheora.dylib"
  "lib/libgsttimecode.dylib"
  "lib/libgsttranscode.dylib"
  "lib/libgstttmlsubs.dylib"
  "lib/libgsttwolame.dylib"
  "lib/libgsttypefindfunctions.dylib"
  "lib/libgstudp.dylib"
  "lib/libgstunixfd.dylib"
  "lib/libgsturidownloader-1.0.0.dylib"
  "lib/libgstvideo-1.0.0.dylib"
  "lib/libgstvideobox.dylib"
  "lib/libgstvideoconvertscale.dylib"
  "lib/libgstvideocrop.dylib"
  "lib/libgstvideofilter.dylib"
  "lib/libgstvideofiltersbad.dylib"
  "lib/libgstvideoframe_audiolevel.dylib"
  "lib/libgstvideomixer.dylib"
  "lib/libgstvideoparsersbad.dylib"
  "lib/libgstvideorate.dylib"
  "lib/libgstvideosignal.dylib"
  "lib/libgstvideotestsrc.dylib"
  "lib/libgstvmnc.dylib"
  "lib/libgstvoaacenc.dylib"
  "lib/libgstvolume.dylib"
  "lib/libgstvorbis.dylib"
  "lib/libgstvpx.dylib"
  "lib/libgstwavenc.dylib"
  "lib/libgstwavpack.dylib"
  "lib/libgstwavparse.dylib"
  "lib/libgstwebp.dylib"
  "lib/libgstwebrtc-1.0.0.dylib"
  "lib/libgstwebrtc.dylib"
  "lib/libgstwebrtcdsp.dylib"
  "lib/libgstwebrtcnice-1.0.0.dylib"
  "lib/libgstwildmidi.dylib"
  "lib/libgstx265.dylib"
  "lib/libgstxingmux.dylib"
  "lib/libgsty4mdec.dylib"
  "lib/libgsty4menc.dylib"
  "lib/libgstzxing.dylib"
)

is_protected() {
  local rel="$1"
  local item
  for item in "${PROTECTED[@]}"; do
    [[ "${rel}" == "${item}" ]] && return 0
  done
  return 1
}

inside_root() {
  local target="$1"
  local resolved
  if [[ -e "${target}" || -L "${target}" ]]; then
    resolved="${target:A}"
  else
    resolved="${target}"
  fi
  [[ "${resolved}" == "${root}" || "${resolved}" == "${root}/"* ]]
}

size_of() {
  if [[ -e "$1" ]]; then
    du -sh "$1" | awk '{print $1}'
  else
    print -r -- "absent"
  fi
}

before="$(du -sh "${root}" | awk '{print $1}')"
removed=0
skipped=0

for rel in "${PRUNE_PATHS[@]}"; do
  if [[ -z "${rel}" || "${rel}" == /* || "${rel}" == *".."* ]]; then
    print -u2 -- "prune-wine: refusing unsafe relative path: ${rel}"
    exit 1
  fi
  if is_protected "${rel}"; then
    print -u2 -- "prune-wine: refusing protected path: ${rel}"
    exit 1
  fi
  target="${root}/${rel}"
  if ! inside_root "${target}"; then
    print -u2 -- "prune-wine: refusing path outside Wine root: ${target}"
    exit 1
  fi
  if [[ ! -e "${target}" && ! -L "${target}" ]]; then
    skipped=$((skipped + 1))
    continue
  fi
  item_size="$(size_of "${target}")"
  rm -rf "${target}"
  print -r -- "removed ${rel} (${item_size})"
  removed=$((removed + 1))
done

after="$(du -sh "${root}" | awk '{print $1}')"
print -r -- "prune-wine: removed ${removed} paths, already absent ${skipped}"
print -r -- "prune-wine: ${before} -> ${after}  (${root})"

if [[ ! -f "${root}/lib/wine/x86_64-unix/winecoreaudio.so" ]]; then
  print -u2 -- "prune-wine: winecoreaudio.so is missing after prune"
  exit 1
fi
if [[ ! -f "${root}/lib/wine/x86_64-unix/coreaudio-original.so" ]]; then
  print -u2 -- "prune-wine: coreaudio-original.so is missing after prune"
  exit 1
fi
