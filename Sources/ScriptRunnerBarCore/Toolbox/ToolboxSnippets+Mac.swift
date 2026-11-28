/// Facts about this Mac, for the health and hardware built-ins.
extension ToolboxSnippets {
    /// Battery, memory, disk, Wi-Fi and model readers, plus grading thresholds.
    static let macFacts = #"""
    # Facts about this Mac: battery, memory, disk, Wi-Fi, model, file kinds and
    # the thresholds scripts grade by. Fills global hashes or hands back REPLY.

    readonly DATA_VOLUME=/System/Volumes/Data

    # --- Battery ---------------------------------------------------------------------

    typeset -gA battery

    # ioreg prints negative currents as unsigned 64-bit numbers, too big for zsh.
    # Real currents stay far below a billion mA, so the last nine digits are
    # enough: x - 2^64 == (last nine digits of x) - 709551616.
    signed_ma() {
      if (( ${#1} >= 19 )); then REPLY=$(( 10#${1[-9,-1]} - 709551616 )); else REPLY=$1; fi
    }

    # battery[present] is 0 on Macs without one. Other keys: charge, state,
    # remaining, health, condition, cycles, full_mah, design_mah, temp_c,
    # watts (+ charging, - draining), adapter_w, low_power.
    battery_read() {
      battery=(present 0)
      local batt=$(pmset -g batt 2>/dev/null)
      [[ $batt =~ $'InternalBattery[^\t]*\t([0-9]+)%; ([^;]+)' ]] || return 1
      battery+=(present 1 charge $match[1] state $match[2])
      [[ $batt =~ '([0-9]+:[0-9]+) remaining' && $match[1] != 0:00 ]] && battery[remaining]=$match[1]

      local io=$(ioreg -rn AppleSmartBattery 2>/dev/null) key value
      local -A raw
      for key in CycleCount DesignCapacity NominalChargeCapacity AppleRawMaxCapacity MaxCapacity Temperature Voltage Amperage; do
        [[ $io =~ "\"$key\" = ([0-9]+)" ]] && raw[$key]=$match[1]
      done
      battery[cycles]=${raw[CycleCount]-}
      battery[design_mah]=${raw[DesignCapacity]-}
      # Apple Silicon reports MaxCapacity as a percentage, Intel in mAh.
      local full=${raw[NominalChargeCapacity]:-${raw[AppleRawMaxCapacity]:-}}
      [[ -z $full ]] && (( ${raw[MaxCapacity]:-0} > 100 )) && full=${raw[MaxCapacity]}
      battery[full_mah]=$full
      [[ -n ${raw[Temperature]-} ]] && battery[temp_c]=$(( raw[Temperature] / 100.0 ))
      if [[ -n ${raw[Voltage]-} && -n ${raw[Amperage]-} ]]; then
        signed_ma ${raw[Amperage]}
        battery[watts]=$(( raw[Voltage] * REPLY / 1e6 ))
      fi

      # Apple's own verdict, when this macOS offers it.
      local profile=$(system_profiler SPPowerDataType 2>/dev/null)
      [[ $profile =~ 'Condition: ([^'$'\n'']+)' ]] && battery[condition]=$match[1]
      if [[ $profile =~ 'Maximum Capacity: ([0-9]+)%' ]]; then
        battery[health]=$match[1]
      elif [[ -n $full && -n ${battery[design_mah]} ]]; then
        battery[health]=$(( int(full * 100.0 / battery[design_mah] + 0.5) ))
      fi

      [[ $(pmset -g ac 2>/dev/null) =~ 'Wattage = ([0-9]+)W' ]] && battery[adapter_w]=$match[1]
      [[ $(pmset -g 2>/dev/null) =~ 'lowpowermode +([01])' ]] && battery[low_power]=$match[1]
      return 0
    }

    # --- Memory, disk, time ----------------------------------------------------------

    typeset -gA memory

    # memory: total (bytes), used_pct, pressure (1 normal, 2 warning, 4 critical).
    memory_read() {
      local free=$(memory_pressure -Q 2>/dev/null | awk -F': ' '/free percentage/ {sub(/%/, "", $2); print $2}')
      memory=(
        total    $(sysctl -n hw.memsize)
        used_pct $(( 100 - ${free:-0} ))
        pressure $(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || print 1)
      )
    }

    # reply=(total available) in bytes for the volume holding $1. APFS volumes
    # share their container, so "used" means everything not available.
    disk_read() {
      local -a df=(${=$(df -k "${1:-$DATA_VOLUME}" 2>/dev/null | tail -1)})
      reply=($(( df[2] * 1024 )) $(( df[4] * 1024 )))
    }

    boot_time() { REPLY=$(sysctl -n kern.boottime | awk -F'[ ,]+' '{print $4}') }

    # --- Wi-Fi -----------------------------------------------------------------------

    # The joined network's name, or empty: macOS hides it from apps without
    # Location access.
    wifi_name() {
      local ssid=$(ipconfig getsummary "$1" 2>/dev/null | awk -F' : ' '/^ +SSID :/ {print $2; exit}')
      [[ $ssid == '<redacted>' ]] && ssid=''
      REPLY=$ssid
    }

    # --- Files -----------------------------------------------------------------------

    # Category : extensions. Order is the display order; Other takes the rest.
    readonly -a CATEGORIES=(
      "Images:jpg jpeg png gif heic webp svg tif tiff bmp raw avif"
      "Documents:pdf doc docx xls xlsx ppt pptx txt rtf md csv pages numbers key odt epub"
      "Archives:zip tar gz tgz bz2 xz 7z rar"
      "Installers:dmg pkg mpkg ipa apk xip iso"
      "Video:mp4 mov mkv avi webm m4v"
      "Audio:mp3 wav m4a aac flac aiff ogg"
      "Code:json xml yaml yml sh py js ts swift html css log sql har"
    )

    # extension -> category, filled once. Use ${category_of[${${file:e}:l}]:-Other}.
    typeset -gA category_of
    () {
      local entry ext
      for entry in $CATEGORIES; do
        for ext in ${=entry#*:}; do category_of[$ext]=${entry%%:*}; done
      done
    }

    # --- Verdicts --------------------------------------------------------------------
    # One place for the thresholds, so every script grades the same way.
    # Each hands back a level in REPLY: 0 Poor, 1 Fair, 2 Good, 3 Great.

    disk_level() { grade down $1 95 90 75 }

    health_level() { grade up $1 70 80 90 }

    # macOS fills spare memory with cache on purpose, so pressure, not the
    # percentage in use, decides whether memory is a problem.
    memory_level() {
      case ${memory[pressure]} in
        1) grade down ${memory[used_pct]} 100 100 60 ;;
        2) REPLY=1 ;;
        *) REPLY=0 ;;
      esac
    }

    # A nearly empty battery is only a worry while it is draining.
    charge_level() {
      if [[ ${battery[state]} == discharging ]]; then grade up ${battery[charge]} 5 10 20; else REPLY=3; fi
    }

    # --- Identity --------------------------------------------------------------------

    # "MacBook Pro (16-inch, Nov 2024)" on Apple Silicon, else "MacBook Pro".
    # ioreg stores the long name as data, which plutil hands back as base64.
    model_name() {
      REPLY=$(ioreg -arc IOPlatformDevice -k product-name 2>/dev/null |
        plutil -extract 0.product-name raw -o - - 2>/dev/null | base64 -D 2>/dev/null | tr -d '\0')
      [[ -n $REPLY ]] && return
      REPLY=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/ {print $2; exit}')
    }
    """#
}
