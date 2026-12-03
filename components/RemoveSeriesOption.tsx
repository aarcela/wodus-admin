'use client';

import { useEffect, useState } from 'react';
import { Loader2, Repeat } from 'lucide-react';
import { classService } from '@/lib/services/classService';
import { useLanguage } from '@/components/LanguageContext';
import { useTenant } from '@/components/TenantContext';
import { addDaysToDateStr, getGymDateFromIso, weekdayIndex } from '@/lib/utils/date';
import { capitalizeFirst, formatWeekdayShort } from '@/lib/utils/format-date';

/** Monday-first week; values match `weekdayIndex` (0 = Sunday). 2026-11-09 is a Monday. */
const WEEK = [1, 2, 3, 4, 5, 6, 0].map((value, i) => ({ value, sample: addDaysToDateStr('2026-11-09', i) }));

export type RemoveSeriesState = { enabled: boolean; weekdays: number[]; count: number | null };

/**
 * Inside the "Remove athlete" dialog: optionally also clear the athlete's booked spots in the
 * following classes of the same type and time. Shows how many bookings that will remove.
 */
export default function RemoveSeriesOption({
  bookingId,
  classStartTime,
  onChange,
}: {
  bookingId: string;
  classStartTime: string;
  onChange: (state: RemoveSeriesState) => void;
}) {
  const { t, lang } = useLanguage();
  const { timezone } = useTenant();
  const [enabled, setEnabled] = useState(false);
  const [weekdays, setWeekdays] = useState<number[]>(() => [
    weekdayIndex(getGymDateFromIso(classStartTime, timezone)),
  ]);
  const [answer, setAnswer] = useState<{ key: string; count: number | null } | null>(null);

  const key = enabled && weekdays.length > 0 ? `${bookingId}:${[...weekdays].sort().join(',')}` : null;
  const count = key !== null && answer?.key === key ? answer.count : null;
  const loading = key !== null && answer?.key !== key;

  useEffect(() => {
    onChange({ enabled, weekdays, count });
  }, [enabled, weekdays, count, onChange]);

  useEffect(() => {
    if (!key) return;
    let cancelled = false;
    classService
      .removeSeries({ bookingId, weekdays, commit: false })
      .then((result) => {
        if (!cancelled) setAnswer({ key, count: result.items.length });
      })
      .catch((error) => {
        console.error('Remove series preview error:', error);
        if (!cancelled) setAnswer({ key, count: null });
      });
    return () => {
      cancelled = true;
    };
    // `key` covers bookingId and weekdays.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);

  const toggleDay = (day: number) =>
    setWeekdays((prev) => (prev.includes(day) ? prev.filter((d) => d !== day) : [...prev, day]));

  return (
    <div className={`mt-3 rounded-xl border p-3 text-left ${enabled ? 'border-pits-warning/40 bg-pits-warning-soft' : 'border-pits-edge'}`}>
      <label className="flex items-center gap-3 min-h-9 cursor-pointer">
        <input
          type="checkbox"
          checked={enabled}
          onChange={(e) => setEnabled(e.target.checked)}
          className="w-4 h-4 rounded border-pits-edge text-pits-primary focus:ring-pits-primary/40"
        />
        <Repeat size={14} className="text-pits-dim" aria-hidden />
        <span className="text-sm font-semibold text-pits-text">{t('Also remove from following classes')}</span>
      </label>

      {enabled && (
        <div className="mt-3 space-y-2">
          <div className="grid grid-cols-7 gap-1.5" role="group" aria-label={t('Repeat on')}>
            {WEEK.map((day) => {
              const on = weekdays.includes(day.value);
              return (
                <button
                  key={day.value}
                  type="button"
                  aria-pressed={on}
                  onClick={() => toggleDay(day.value)}
                  className={`h-9 rounded-lg text-xs font-semibold border ${
                    on
                      ? 'bg-pits-primary border-pits-primary text-pits-dark-text'
                      : 'bg-pits-surface-elevated border-pits-edge text-pits-dim'
                  }`}
                >
                  {capitalizeFirst(formatWeekdayShort(day.sample, lang)).slice(0, 3)}
                </button>
              );
            })}
          </div>
          <p className="text-xs text-pits-dim inline-flex items-center gap-1.5" aria-live="polite">
            {loading && <Loader2 size={12} className="animate-spin" />}
            {weekdays.length === 0
              ? t('Pick at least one day.')
              : count !== null
                ? count === 1
                  ? t('1 booking will be removed. Attended history stays.')
                  : t('{{count}} bookings will be removed. Attended history stays.', { count })
                : null}
          </p>
        </div>
      )}
    </div>
  );
}
