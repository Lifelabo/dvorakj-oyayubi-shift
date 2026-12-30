onKeyDown(p_this_key, p_lang="")
;; 同時打鍵の設定
; ----------------------------------------------------------
; キーを押し下げたときの処理
; 一定時間以内にキーを複数個押し下げたときには、それらのキーを組み合わせる処理を行う
; キーを単独で押し下げたときには、そのキーの情報を保持するよう設定し、何も出力しない
; ----------------------------------------------------------
{
    global arr_bufKey
    global time_of_input_key
    global MaximalGT
    global debug_new_proc
    global is_last_output_with_shift
    global bufKey_serial
    global timer_continues := False

    ;; 文字を送っている間に次のキーが割り込むと、
    ;; 送信中のキーがもう一度処理され、割り込んだキーが失われる
    ;; このスレッドが終わるまで、次のキーの処理を待たせる（キーは失われない）
    Critical

    ;; Microsoft IME が送り直したキーは配列を適用済みなので、そのまま出力する
    if ( is_key_resent_by_msime(p_this_key) ) {
        ;; 直前にシフトキーとともに送ったときは、送り直されたキーにシフトキーが含まれない
        send( ( is_last_output_with_shift ? "+" : "" ) . "{" . SubStr(p_this_key, 2) . "}" )
        return
    }

    ;; arr_bufKey にキーの情報が格納されているとき
    if ( arr_bufKey.len() ) {
        ;; 新しいキーの情報を追加する
        arr_bufKey.append(p_this_key)

        ;; 新しく入力したキーに、時間の情報を結びつける
        time_of_input_key.insert(p_this_key, A_TickCount)
    } else { ; arr_bufKey に何も情報が格納されていないとき
        setTimer, onKeyUp, %MaximalGT%

        ;; 出力する入力方式を確定する
        if (p_lang = "") {
            p_lang := GetOutputLang()
        }
        

        ;; 新しいキーの情報を追加する
        arr_bufKey := Array(p_lang, p_this_key)
        bufKey_serial := bufKey_serial ? bufKey_serial + 1 : 1

        ;; 新しく入力したキーに、時間の情報を結びつける
        time_of_input_key := Object(p_this_key, A_TickCount)
    }


    ;; キー入力をさらに待機する必要がないとき
    if ( Get_next_KCmb( arr_bufKey.first(), arr_bufKey.rest() ) = False) {
        GoSub, onKeyUp
    }


    Return
}



;; Microsoft IME が送り直したキーか
;;
;; Microsoft IME は、カナロックが入力方式と違うときに文字キーを受け取ると、
;; カナロックのキー (vk15) と、受け取ったキーを続けて送り直す
;; （文字として送ったものは、カナロックを切り替えるだけで送り直さない）
;; カナロックのキーを検出した時刻は keyhook/40-Kana-Key.ahk で記録する
is_key_resent_by_msime(p_this_key) {
    global msime_kana_lock_time
    global sc_keys_of_last_output

    if ( msime_kana_lock_time = "" ) {
        return False
    }

    if ( A_TickCount - msime_kana_lock_time >= 100 ) {
        msime_kana_lock_time := ""
        return False
    }

    ;; 直前に送ったキーと違うなら、ユーザーが次に押したキーである
    ;; （送り直されたキーをもう一度変換すると、送り直しが際限なく続くことがある）
    return ( RegExMatch(p_this_key, "i)^_sc[0-9a-f]{3}$") && InStr(sc_keys_of_last_output, p_this_key) ) ? True : False
}



;; さらにキー入力を待機する必要があるか？
Get_next_KCmb( p_lang, p_arr_keys ) {
    global  English_max_num_of_each_key
    global Japanese_max_num_of_each_key

    global window_title

    total_num_of_keys := p_arr_keys.len()


    for index, value in p_arr_keys {
        ;; キー毎の最大同時打鍵数を取得する
        num_of_the_key  := ( p_lang = "en" ) ?  English_max_num_of_each_key[window_title, value]
                        :                      Japanese_max_num_of_each_key[window_title, value]

        if ( total_num_of_keys >= num_of_the_key ){
            return false
        }
    }

    return true
}



Send_onKeyUp( p_lang, p_arr_keys ) {
    ;; この関数に渡されたキーの総数を取得する
    total_num_of_keys := p_arr_keys.len()

    ;; 入力されたキーが 1 つだけのとき
    if ( total_num_of_keys = 1) {
        ;; すぐに出力する
        renew_bufKey := send_str_by_sequential_strokes( p_arr_keys.first(), p_lang )
    } else { ; 入力されたキーが 2 つ以上のとき
        renew_bufKey := send_str_by_sequential_strokes( "(" p_arr_keys.join("") ")", p_lang )
    }

    ;; 同時に打鍵するキーとして使われなかったものがあるとき
    if ( renew_bufKey ) {
        ;; キー情報を配列に変換して返す
        ;; [1]: 最も古いキー
        ;; [2]: その次に古いキー

        ;; renew_bufKey は最新のキー情報が先頭にあるので
        ;; reverse() を適用する
        return conv_string_to_array_for_setting_of_keyboard( renew_bufKey ).reverse()
    } else {
        return Array()
    }
}


onKeyUp:
; ----------------------------------------------------------
; キーを押し上げたときの処理
; ----------------------------------------------------------
    ;; タイマーから実行されたとき
    if !( A_IsCritical ) {
        ;; IME の状態を調べている間などに押されたキーは、まだ処理されずに待っていることがある
        ;; 待機時間内に押されたキーを見落とさないよう、先に処理する
        bufKey_serial_at_timeout := bufKey_serial
        Critical, Off
        Sleep, -1

        ;; その間に、待っていたキーの処理が終わり、次のキーの待機が始まったとき
        if ( bufKey_serial != bufKey_serial_at_timeout ) {
            return
        }
    }

    ;; タイマーから実行されたときも、次のキーに割り込ませない
    ;; 理由は onKeyDown を参照
    Critical

    if ( arr_bufKey.len() ) {
        ;; 出力処理を行う
        arr_renew_bufKey := Send_onKeyUp( arr_bufKey.first()
                                        , arr_bufKey.rest() )

        ;; 同時に打鍵するキーとして使われなかったものがあるとき
        if ( arr_renew_bufKey.len() ) {
            ;; 判定し直すキーを設定する
            arr_bufKey := arr_renew_bufKey.clone().insert2(1, arr_bufKey.first())

            ;; キー入力の待機状態を延長する
            ;; 判定し直すキーを入力した時間を呼び出す
            setTimer, onKeyUp, % MaximalGT - ( A_TickCount - time_of_input_key[arr_bufKey.rest().first()] )

            ;; スレッドをここで終了する
            ;; こうしないと、タイマーが停止してしまう
            return
        } else {
            arr_bufKey := Array()
            time_of_input_key := Object()
        }
    }

    ;; タイマーを停止する
    setTimer, onKeyUp, Off
Return