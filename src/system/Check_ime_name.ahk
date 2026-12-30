;; -*-mode: ahk; coding:utf-8-with-signature-dos-*-"


;; 使用中の IME を定期的に調べ、設定に反映する
;; (src/IME/detect_ime.ahk)
Check_IME_name:
	if ( is_waiting_for_simultaneous_key("Check_IME_name") ) {
		return
	}
	update_settings_for_active_ime()
return
