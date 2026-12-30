;; -*-mode: ahk; coding:utf-8-with-signature-dos-*-"

;;; 使用中の IME の種類と、その IME の入力方式（かな入力／ローマ字入力）を判定する
;;;
;;; Microsoft IME では、IME_GetConvMode() の「ローマ字入力」のビット (0x10) が実際の設定と一致しない。
;;; ローマ字入力の設定でも 0x09 や 0x0B を返すことがあり、かな入力の設定でも 0x19 を返すことがある。
;;; そのため、このビットは Microsoft IME の判定には使わない（新旧とも）。


;; 使用中の IME の種類を返す
;;   "msime"     : 新しい Microsoft IME
;;   "msime_old" : 以前のバージョンの Microsoft IME
;;   "google"    : Google 日本語入力
;;   "atok"      : ATOK
;;   "other"     : その他の IME
;;   ""          : 判定できない、または IME ではないキーボード
get_active_ime_kind() {
    kind := get_active_ime_family()

    return ( ( kind = "msime" ) && is_old_msime() ) ? "msime_old" : kind
}


;; 以前のバージョンの Microsoft IME を使う環境か
is_old_msime() {
    static build_number := ""

    ;; 新しい Microsoft IME は Windows 10 バージョン 2004 (19041) から
    if ( build_number = "" ) {
        RegRead, build_number, HKEY_LOCAL_MACHINE, SOFTWARE\Microsoft\Windows NT\CurrentVersion, CurrentBuildNumber
    }
    if ( build_number < 19041 ) {
        return True
    }

    ;; 「以前のバージョンの Microsoft IME を使う」
    RegRead, value, HKEY_CURRENT_USER, Software\Microsoft\Input\TSF\Tsf3Override\{03b5835f-f03c-411b-9ce2-aa23e1171e36}, NoTsf3Override2
    return ( value = 1 )
}


;; 使用中の IME の種類を、Microsoft IME の新旧を区別せずに返す
get_active_ime_family() {
    static profile_mgr := ""
    static last_profile := ""
    static last_kind := ""

    if ( profile_mgr = "" ) {
        ;; ITfInputProcessorProfileMgr (Windows Vista 以降)
        try {
            profile_mgr := ComObjCreate("{33C53A50-F456-4884-B049-85FD643ECFED}"
                                      , "{71C6E74C-0F28-11D8-A82A-00065B84435C}")
        } catch e {
            profile_mgr := 0
        }
    }

    if ( profile_mgr ) {
        ;; GUID_TFCAT_TIP_KEYBOARD
        VarSetCapacity(catid, 16, 0)
        DllCall("ole32\CLSIDFromString", "WStr", "{34745C63-B2F0-4784-8B67-5E12C8701A31}", "Ptr", &catid)

        ;; TF_INPUTPROCESSORPROFILE
        ;;   0: dwProfileType, 4: langid, 8: clsid, 24: guidProfile, ...
        VarSetCapacity(profile, 96, 0)

        ;; ITfInputProcessorProfileMgr::GetActiveProfile
        hr := DllCall(NumGet(NumGet(profile_mgr + 0) + 10 * A_PtrSize)
                    , "Ptr", profile_mgr, "Ptr", &catid, "Ptr", &profile, "Int")

        ;; TF_PROFILETYPE_INPUTPROCESSOR = 1
        if ( ( hr = 0 ) && ( NumGet(profile, 0, "UInt") = 1 ) ) {
            clsid := guid_to_string(&profile + 8)
            guid_profile := guid_to_string(&profile + 24)
            langid := Format("0x{:08x}", NumGet(profile, 4, "UShort"))

            if ( last_profile != clsid . guid_profile ) {
                last_kind := get_ime_kind_from_profile(clsid, langid, guid_profile)
                last_profile := clsid . guid_profile
            }

            return last_kind
        }
    }

    ;; TSF に対応していない、従来の方式の IME
    layout_text := Get_Layout_Text()
    SetFormat, Integer, D

    return get_ime_kind_from_name(layout_text)
}


get_ime_kind_from_profile(clsid, langid, guid_profile) {
    if ( clsid = "{03B5835F-F03C-411B-9CE2-AA23E1171E36}" ) {
        return "msime"
    }

    if ( A_Is64bitOS ) {
        SetRegView, 64
    }
    RegRead, description, HKEY_LOCAL_MACHINE, % "SOFTWARE\Microsoft\CTF\TIP\" . clsid . "\LanguageProfile\" . langid . "\" . guid_profile, Description
    SetRegView, Default

    kind := get_ime_kind_from_name(description)
    return ( kind ) ? kind : "other"
}


get_ime_kind_from_name(name) {
    return RegExMatch(name, "i)google")        ? "google"
         : RegExMatch(name, "i)atok")          ? "atok"
         : RegExMatch(name, "i)microsoft.*ime") ? "msime"
         :                                       ""
}


guid_to_string(p_guid) {
    VarSetCapacity(str, 80, 0)
    DllCall("ole32\StringFromGUID2", "Ptr", p_guid, "Ptr", &str, "Int", 39)
    return StrGet(&str, "UTF-16")
}


;; IME の入力方式を返す
;;   1  : かな入力
;;   0  : ローマ字入力
;;   "" : 判定できない
get_ime_kana_input(ime_kind) {
    if ( ime_kind = "msime" ) {
        return get_msime_kana_input()
    }

    if ( ime_kind = "google" ) {
        kana := get_googleime_kana_input()
        return ( kana != "" ) ? kana : get_kana_input_from_conv_mode()
    }

    if ( ime_kind = "atok" ) {
        return get_kana_input_from_conv_mode()
    }

    ;; 以前のバージョンの Microsoft IME には、入力方式を確実に取得する方法がない
    ;; （IMJPUEXC.EXE の結果も、実際の入力方式と一致しない）
    return ""
}


;; 入力モードの「ローマ字入力」のビットから判定する（Microsoft IME には使わないこと）
get_kana_input_from_conv_mode() {
    conv_mode := IME_GetConvMode() & 32767

    ;; ひらがな・カタカナのモードでないときや、値を取得できなかったとき
    if not ( conv_mode & 0x01 ) {
        return ""
    }

    return ( conv_mode & 0x10 ) ? 0 : 1
}


;; 新しい Microsoft IME の設定を、Windows 付属のコマンド IMJPUEXC.EXE で取得する
;;   終了コード 0: ローマ字入力 / 1: かな入力 / それ以外: 取得できない
get_msime_kana_input() {
    static last_signature := ""
    static last_time := 0
    static kana := ""
    ;; [Alt] + [ひらがな] が押された時刻 (keyhook/40-Kana-Key.ahk)
    global msime_kana_input_toggle_time

    ;; IME の設定が変更されると値が変わるもの
    RegRead, counter, HKEY_CURRENT_USER, Software\Microsoft\InputMethod\JPN\roaming\mon, Setting
    signature := "_" . counter

    if ( last_signature != "" ) {
        ;; コマンドの起動には時間がかかり、その間はキーの処理が遅れるので、
        ;; 文字を打っている間は確認せず、手が止まるまで待つ
        if ( A_TimeIdlePhysical < 700 ) {
            return kana
        }

        if ( signature = last_signature ) {
            ;; [Alt] + [ひらがな] で切り替えたときにはこの値がすぐには変わらないので、
            ;; 押してから 30 秒間は 3 秒毎に確認する
            is_just_toggled := ( ( msime_kana_input_toggle_time != "" )
                              && ( A_TickCount - msime_kana_input_toggle_time < 30000 ) )

            ;; それ以外のときは、念のため 60 秒以上の間隔で、手が止まっているときに確認する
            if ( is_just_toggled ) {
                if ( A_TickCount - last_time < 3000 ) {
                    return kana
                }
            } else if ( ( A_TickCount - last_time < 60000 )
                     || ( A_TimeIdlePhysical < 2000 ) || ( A_TimeIdlePhysical > 5000 ) ) {
                return kana
            }
        }
    }

    last_signature := signature
    last_time := A_TickCount

    system_dir := ( ( A_PtrSize = 4 ) && A_Is64bitOS ) ? "Sysnative" : "System32"
    exe := A_WinDir . "\" . system_dir . "\IME\IMEJP\IMJPUEXC.EXE"

    if not ( FileExist(exe) ) {
        kana := ""
        return kana
    }

    RunWait, "%exe%" GETKANAINPUT, , Hide UseErrorLevel
    result := ErrorLevel

    ;; 誤った入力方式で文字を送らないよう、判定が変わるときはもう一度確かめる
    if ( ( kana != "" ) && ( result != kana ) ) {
        RunWait, "%exe%" GETKANAINPUT, , Hide UseErrorLevel
        if ( ErrorLevel != result ) {
            return kana
        }
    }

    kana := ( result = "0" ) ? 0
         :  ( result = "1" ) ? 1
         :                     ""
    return kana
}


;; Google 日本語入力の設定ファイル config1.db (Protocol Buffers) から
;; preedit_method（フィールド番号 40、0: ローマ字入力 / 1: かな入力）を取り出す
;; https://github.com/google/mozc/blob/master/src/protocol/config.proto
get_googleime_kana_input( path="" ) {
    static last_signature := ""
    static kana := ""

    if ( path = "" ) {
        EnvGet, user_profile, USERPROFILE
        path := user_profile . "\AppData\LocalLow\Google\Google Japanese Input\config1.db"
    }

    FileGetTime, modified_time, %path%
    if ( ErrorLevel ) {
        return ""
    }

    if ( path . modified_time = last_signature ) {
        return kana
    }

    file := FileOpen(path, "r")
    if not ( IsObject(file) ) {
        return ""
    }

    size := file.Length
    VarSetCapacity(data, size + 1, 0)
    file.Seek(0)
    size := file.RawRead(data, size)
    file.Close()

    last_signature := path . modified_time
    kana := parse_preedit_method(&data, size)
    return kana
}


parse_preedit_method(p_data, size) {
    pos := 0
    ;; 設定ファイルに項目がないときの既定値はローマ字入力
    method := 0

    while ( pos < size ) {
        tag := read_varint(p_data, size, pos)
        field_number := tag >> 3
        wire_type := tag & 7

        if ( wire_type = 0 ) {
            value := read_varint(p_data, size, pos)
            if ( field_number = 40 ) {
                method := value
            }
        }
        else if ( wire_type = 1 ) {
            pos += 8
        }
        else if ( wire_type = 2 ) {
            length := read_varint(p_data, size, pos)
            pos += length
        }
        else if ( wire_type = 5 ) {
            pos += 4
        }
        else {
            ;; 想定外の形式
            return ""
        }
    }

    ;; 途中で切れているとき
    if ( pos != size ) {
        return ""
    }

    return ( method = 1 ) ? 1 : 0
}


read_varint(p_data, size, ByRef pos) {
    value := 0
    shift := 0

    while ( pos < size ) {
        byte := NumGet(p_data + 0, pos, "UChar")
        pos += 1
        if ( shift < 63 ) {
            value |= ( byte & 0x7F ) << shift
        }
        shift += 7
        if not ( byte & 0x80 ) {
            break
        }
    }

    return value
}


;; 使用中の IME がかな入力の状態か
is_ime_in_kana_input() {
    global active_ime_kind
    global active_ime_kana_input
    global IME_ConvMode

    if ( ( active_ime_kind = "msime" ) || ( active_ime_kind = "msime_old" ) ) {
        return ( active_ime_kana_input = 1 )
    }

    return ( IME_ConvMode < 16 )
}


;; 使用中の IME に合わせて、以下の設定を自動的に切り替える
;;   「Google 日本語入力を使用している」
;;   「かな入力用の設定で日本語入力用配列を使用する」
;;
;; 判定結果が変化したときにだけ設定を変更する。
;; そのため、設定画面で手動で変更した内容は、次に判定結果が変化するまで維持される。
update_settings_for_active_ime( is_startup=False ) {
    global
    local kind, kana, google, state, is_changed, old_layout_state, new_layout_state
    static last_kana := Object()
    static pending_state := ""
    static applied_state := ""

    kind := get_active_ime_kind()
    if ( kind = "" ) {
        return
    }

    ;; 一時的に判定できないときは、同じ IME の前回の結果を使う
    kana := get_ime_kana_input(kind)
    if ( kana = "" ) {
        kana := last_kana[kind]
    } else {
        last_kana[kind] := kana
    }

    google := ( kind = "google" ) ? 1 : 0
    state := kind . "," . kana . "," . nJapaneseLayoutMode

    ;; 切り替えの途中の値を拾わないように、2 回続けて同じ結果になってから反映する
    if ( ( state != pending_state ) && !( is_startup ) ) {
        pending_state := state
        return
    }
    pending_state := state

    active_ime_kind := kind
    active_ime_kana_input := kana

    if ( state = applied_state ) {
        return
    }
    applied_state := state

    old_layout_state := Is_kana_typing_mode . "," . ( Is_kana_typing_mode && Is_googleime_mode_auto_detected )
    is_changed := False

    Is_googleime_mode_auto_detected := google
    if ( Is_googleime_mode != google ) {
        Is_googleime_mode := google
        write_value_to_ini("key", "Is_googleime_mode", google)
        is_changed := True
    }

    ;; 「日本語入力用配列を常に使用する」ときは IME を使わないので、IME の設定に合わせない
    if ( ( kana != "" ) && ( nJapaneseLayoutMode != 3 ) && ( Is_kana_typing_mode != kana ) ) {
        Is_kana_typing_mode := kana
        write_value_to_ini("key", "Is_kana_typing_mode", kana)
        is_changed := True
    }

    if ( is_startup ) {
        ;; 設定画面と配列は、この後で読み込まれる
        return
    }

    if ( is_changed ) {
        SendIMESetting_to_GUI(Is_googleime_mode, Is_kana_typing_mode)
    }

    ;; 出力する文字列は配列を読み込むときに変換されるので、読み込み直す
    new_layout_state := Is_kana_typing_mode . "," . ( Is_kana_typing_mode && Is_googleime_mode_auto_detected )
    if ( old_layout_state != new_layout_state ) {
        read_layout_of_Japanese( FilePathOfUserJapaneseLayout )
    }
}
