package com.adayo.proxy.audio;

import com.adayo.proxy.audio.jni.YMU836;

/**
 * bye-bye-dts-fixer: возврат входного усиления DSP после снятия mute.
 *
 * Драйвер AK7738 при каждом снятии mute (setMuteMode(0)) пишет входное усиление
 * медиа 18 и FM 19, а настройки DSP, которые загружаются при выборе режима DTS,
 * рассчитаны на 22 и 24. Из-за этого DTS «слетал» после смены источника, кнопки MUTE,
 * снятия mute громкостью, системного mute (например, от голосового ассистента).
 * Вызывается из AudioDspManager.setMuteMode в AdayoSettingsService и SourceMngService.
 * В режиме DTS 0 (выключен) усиление не трогается. Ничего не пишет в журнал.
 */
final class HavalDtsGain {
    private static final int MEDIA_DIGITAL_GAIN = 22;
    private static final int FM_ANALOG_GAIN = 24;

    private HavalDtsGain() {
    }

    static void afterSetMuteMode(int muteMode, int result) {
        if (muteMode != 0 || result != 0) {
            return;
        }
        try {
            int[] srcMode = YMU836.jni_native_getSrcMode();
            if (srcMode == null || srcMode.length == 0 || srcMode[0] < 1 || srcMode[0] > 10) {
                return;
            }
            YMU836.jni_native_setDigitalInputGain(MEDIA_DIGITAL_GAIN);
            YMU836.jni_native_setAnalogInputGain(FM_ANALOG_GAIN);
        } catch (RuntimeException | LinkageError ignored) {
            // DSP недоступен: оставляем как есть
        }
    }
}
