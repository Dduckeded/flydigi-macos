#!/bin/zsh
set -eu
cd "${0:A:h}"
umask 077
src="$HOME/Library/Application Support/com.franke.Whisky/Libraries/Wine"
root="$PWD/Wine"
lib=lib/wine/x86_64-unix
export WINEPREFIX="$HOME/Library/Containers/com.franke.Whisky/Bottles/B910514B-BA1F-43EA-8758-2B73F4394EFA"
exe='C:\Program Files\Flydigi\Engine\xHaptics Engine.exe'
[[ -f "$WINEPREFIX/drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe" ]] || { print '没有找到飞智引擎。'; exit 1; }
if [[ ! -d "$root" ]]; then
    temp=$(mktemp -d "$PWD/runtime.XXXXXX")
    cp -cR "$src/." "$temp/"
    mv "$temp/$lib/winecoreaudio.so" "$temp/$lib/coreaudio-original.so"
    mv "$temp" "$root"
fi
hash=$(shasum -a 256 "$root/$lib/coreaudio-original.so")
[[ ${hash%% *} == cbb4eecfa1ad23815284e2b08fca86b03d51d502ba3a5558d4a62b98b064e492 ]] || { print 'Wine 版本不匹配，停止加载。'; exit 1; }
so="$root/$lib/winecoreaudio.so"
if [[ ! -f "$so" || bridge.m -nt "$so" ]]; then
    clang -arch x86_64 -mmacosx-version-min=14.2 -dynamiclib -O2 -Wall -fobjc-arc \
        -framework Foundation -framework CoreAudio -install_name @rpath/fd-loopback.so \
        -Wl,-rpath,@loader_path bridge.m -o "$so.new"
    codesign -s - -f "$so.new"
    mv "$so.new" "$so"
fi
bridge="$PWD/xinput-bridge"
dll="$WINEPREFIX/drive_c/Program Files/Flydigi/Engine/xinput1_4.dll"
state="$WINEPREFIX/drive_c/flydigi-xinput.bin"
if [[ ! -x "$bridge" || xinput-bridge.m -nt "$bridge" ]]; then
    clang -fobjc-arc -O2 -Wall -framework Foundation -framework IOKit -framework IOUSBHost \
        xinput-bridge.m -o "$bridge"
fi
if [[ ! -f "$dll" || xinput1_4.c -nt "$dll" || xinput1_4.def -nt "$dll" ]]; then
    x86_64-w64-mingw32-gcc -shared -O2 -Wall xinput1_4.c xinput1_4.def -o "$dll"
fi
if ! pgrep -f '/FlydigiLoopback/xinput-bridge' >/dev/null; then
    nohup "$bridge" "$state" >/dev/null 2> "$PWD/xinput-bridge.log" &
fi
if pgrep -f 'xHaptics Engine.exe' >/dev/null; then
    print '飞智引擎已经在运行。'
    print '这个窗口可以关掉，引擎会继续运行。'
    read -k 1 -s
    exit 0
fi
export PATH="$root/bin:$PATH" DYLD_FALLBACK_LIBRARY_PATH="$root/lib"
export WINEDLLOVERRIDES='winemenubuilder.exe=d;winebrowser.exe=d;xinput1_4=n;xinput1_3=n;xinput9_1_0=n' WINEDEBUG=-all
# Keep this launch from opening the default browser.
"$root/bin/wine" reg add 'HKCU\Software\Classes\http\shell\open\command' /ve /d 'C:\windows\system32\cmd.exe /c exit 0' /f >/dev/null
"$root/bin/wine" reg add 'HKCU\Software\Classes\https\shell\open\command' /ve /d 'C:\windows\system32\cmd.exe /c exit 0' /f >/dev/null
print '正在启动飞智引擎。这个窗口不会打开空间站。'
print '请保持这个窗口开着。关掉它会一起结束引擎。'
set +e
"$root/bin/wine" "$exe" 2> "$PWD/loopback.log"
code=$?
set -e
print "飞智引擎已退出，退出码 $code。"
print "日志在 $PWD/loopback.log"
print '按任意键关闭这个窗口。'
read -k 1 -s
exit "$code"
