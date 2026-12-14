package com.adayo.midware.settings.service;

import com.adayo.midware.settings.control.VolumeControl;
import com.adayo.midware.settings.database.DBStructEQ;
import com.adayo.midware.settings.utils.SystemServiceUtil;

/**
 * Применение звука на холодном старте, после готовности AK7738.
 * Порядок как у штатного старта (SettingsSvcFunc.duAutoSetFuncByDb), плюс переход
 * через режим 0 перед включением DTS, как при переключении DTS в настройках.
 */
public final class HavalColdBootAudio {
    private HavalColdBootAudio() {
    }

    public static void apply(VolumeControl c, DBStructEQ eq, int[] vols) {
        int mode = eq.best_audio_phoneme;
        boolean sn = isSN();
        c.setLoudnessSwitch(eq.loudness_switch);
        c.setNewFadeBalance(eq.sound_filed_x, eq.sound_filed_y, eq.max_sound_filed);
        if (mode != 0) {
            c.setSrcMode(0);
            volumes(c, vols);
            if (sn) {
                c.setSrcMode(8);
                volumes(c, vols);
            }
        }
        c.setSrcMode(mode);
        volumes(c, vols);
        if (mode != 0) {
            c.setSoundRecover(0);
            if (sn) {
                c.setEQType(eq.sound_effect);
            }
        } else {
            c.setSoundRecover(eq.sound_recover);
            c.setEQType(eq.sound_effect);
            c.setNewFadeBalance(eq.sound_filed_x, eq.sound_filed_y, eq.max_sound_filed);
        }
    }

    private static void volumes(VolumeControl c, int[] vols) {
        for (int i = 0; i <= 16; i++) {
            if (i != 6 && i != 10 && i != 14) {
                c.applySavedStreamVolume(i, vols[i]);
            }
        }
    }

    private static boolean isSN() {
        try {
            SystemServiceUtil u = SystemServiceUtil.getInstance();
            return u != null && u.isSN();
        } catch (RuntimeException e) {
            return false;
        }
    }
}
