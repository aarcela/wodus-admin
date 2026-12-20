'use client';

import { useEffect, useState } from 'react';
import { X, Search, Loader2, UserPlus, AlertTriangle, ChevronLeft, CalendarCheck, Check, Plus } from 'lucide-react';
import { athleteService } from '@/lib/services/athleteService';
import { classService } from '@/lib/services/classService';
import { useLanguage } from '@/components/LanguageContext';
import { useTenant } from '@/components/TenantContext';
import { addDaysToDateStr, getGymDateFromIso, getGymTimeLabel, weekdayIndex } from '@/lib/utils/date';
import { capitalizeFirst, formatDateShort, formatWeekdayShort } from '@/lib/utils/format-date';
import { MAX_SERIES_ATHLETES, maxSeriesUntil, type SeriesBookingResult } from '@/lib/booking-series';

/** Monday-first week; values match `weekdayIndex` (0 = Sunday). 2026-11-09 is a Monday. */
const WEEK = [1, 2, 3, 4, 5, 6, 0].map((value, i) => ({ value, sample: addDaysToDateStr('2026-11-09', i) }));
const WEEK_SHORTCUTS = [4, 8, 12];

export type SeriesRequest = { userIds: string[]; weekdays: number[]; untilDate: string };

interface AthleteOption {
  id: string;
  full_name: string;
  avatar_url: string | null;
  is_solvent: boolean;
}

interface AddToClassModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSelect: (userId: string) => void;
  excludedUserIds: string[];
  adding?: boolean;
  /** The class being booked; enables "Every week". */
  seriesAnchor?: { classId: string; startTime: string; classType: string } | null;
  onSeriesConfirm?: (request: SeriesRequest) => Promise<void>;
}

type PreviewState = { key: string; result: SeriesBookingResult | null; failed: boolean };

function Avatar({ member, size = 'md' }: { member: AthleteOption; size?: 'sm' | 'md' }) {
  const box = size === 'sm' ? 'w-7 h-7 text-[11px]' : 'w-10 h-10 text-xs';
  return (
    <div className={`${box} rounded-full bg-pits-surface-muted border border-pits-edge flex items-center justify-center font-bold text-pits-dim overflow-hidden shrink-0`}>
      {member.avatar_url ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={member.avatar_url} alt="" className="w-full h-full object-cover" />
      ) : (
        member.full_name?.charAt(0)
      )}
    </div>
  );
}

/**
 * Add athletes to the selected class. "This class" books one athlete on tap. "Every week"
 * picks one or more athletes, then days and an end date, with a live preview before booking.
 * Bottom sheet on phones, centered dialog from `sm` up.
 */
export default function AddToClassModal({
  isOpen,
  onClose,
  onSelect,
  excludedUserIds,
  adding = false,
  seriesAnchor = null,
  onSeriesConfirm,
}: AddToClassModalProps) {
  const { t, lang } = useLanguage();
  const { tenantId, timezone } = useTenant();
  const [members, setMembers] = useState<AthleteOption[]>([]);
  const [loading, setLoading] = useState(false);
  const [searchTerm, setSearchTerm] = useState('');
  const [pickedId, setPickedId] = useState<string | null>(null);

  const anchorDate = seriesAnchor ? getGymDateFromIso(seriesAnchor.startTime, timezone) : '';
  const canRepeat = Boolean(seriesAnchor && onSeriesConfirm);
  const [repeat, setRepeat] = useState(false);
  const [weekdays, setWeekdays] = useState<number[]>([]);
  const [untilDate, setUntilDate] = useState('');
  // "Every week": athletes in the order picked (that order wins the last spots), and whether
  // the days / end date step is open.
  const [selectedIds, setSelectedIds] = useState<string[]>([]);
  const [setupOpen, setSetupOpen] = useState(false);
  const [previewState, setPreviewState] = useState<PreviewState | null>(null);
  const [confirming, setConfirming] = useState(false);
  const busy = adding || confirming;

  // Every input that changes the result is in the key; only an answer for the current key is
  // ever shown, so changing the athlete, days or date never leaves an old warning on screen.
  const previewKey =
    isOpen && repeat && setupOpen && selectedIds.length > 0 && seriesAnchor && weekdays.length > 0 && untilDate
      ? JSON.stringify([seriesAnchor.classId, selectedIds, [...weekdays].sort(), untilDate])
      : null;
  const current = previewKey !== null && previewState?.key === previewKey ? previewState : null;
  const preview = current?.result ?? null;
  const previewLoading = previewKey !== null && !current;
  const previewError = Boolean(current?.failed);

  useEffect(() => {
    if (!isOpen) {
      setSearchTerm('');
      setPickedId(null);
      setRepeat(false);
      setSelectedIds([]);
      setSetupOpen(false);
      setPreviewState(null);
      return;
    }
    if (anchorDate) {
      setWeekdays([weekdayIndex(anchorDate)]);
      setUntilDate(addDaysToDateStr(anchorDate, 7 * WEEK_SHORTCUTS[0]));
    }
    if (!tenantId) return;

    const fetchMembers = async () => {
      setLoading(true);
      try {
        setMembers(await athleteService.getBookableMembers(tenantId));
      } catch (error) {
        console.error('Fetch members error:', error);
      } finally {
        setLoading(false);
      }
    };

    void fetchMembers();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- reset only when the modal opens
  }, [isOpen, tenantId]);

  useEffect(() => {
    if (!previewKey || !seriesAnchor) return;
    const key = previewKey;
    let cancelled = false;
    const timer = window.setTimeout(async () => {
      let next: PreviewState;
      try {
        const result = await classService.bookSeries({
          classId: seriesAnchor.classId,
          userIds: selectedIds,
          weekdays,
          untilDate,
          commit: false,
        });
        next = { key, result, failed: false };
      } catch (error) {
        console.error('Series preview error:', error);
        next = { key, result: null, failed: true };
      }
      if (!cancelled) setPreviewState(next);
    }, 250);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
    // previewKey already covers every input below.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [previewKey]);

  useEffect(() => {
    if (!isOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || busy) return;
      if (setupOpen) setSetupOpen(false);
      else onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isOpen, busy, onClose, setupOpen]);

  if (!isOpen) return null;

  // Someone already in this class can still be booked into the following ones.
  const excluded = new Set(repeat ? [] : excludedUserIds);
  const available = members.filter((m) => !excluded.has(m.id));
  const term = searchTerm.trim().toLowerCase();
  const filtered = term ? available.filter((m) => m.full_name.toLowerCase().includes(term)) : available;
  const memberById = new Map(members.map((m) => [m.id, m]));
  const selected = selectedIds.map((id) => memberById.get(id)).filter((m): m is AthleteOption => Boolean(m));
  const step: 'pick' | 'setup' = repeat && setupOpen && selected.length > 0 ? 'setup' : 'pick';
  const atCap = selectedIds.length >= MAX_SERIES_ATHLETES;
  // Opening the keyboard on a phone hides most of the list, so only focus search on larger screens.
  const focusSearch = typeof window !== 'undefined' && window.matchMedia('(min-width: 640px)').matches;

  const pick = (id: string) => {
    if (busy) return;
    if (repeat) {
      setSelectedIds((prev) =>
        prev.includes(id) ? prev.filter((x) => x !== id) : prev.length >= MAX_SERIES_ATHLETES ? prev : [...prev, id],
      );
      return;
    }
    setPickedId(id);
    onSelect(id);
  };

  const unselect = (id: string) => {
    const next = selectedIds.filter((x) => x !== id);
    setSelectedIds(next);
    if (next.length === 0) setSetupOpen(false);
  };

  const switchMode = (next: boolean) => {
    if (busy || next === repeat) return;
    setRepeat(next);
    setPickedId(null);
    setSelectedIds([]);
    setSetupOpen(false);
  };

  const toggleDay = (day: number) =>
    setWeekdays((prev) => (prev.includes(day) ? prev.filter((d) => d !== day) : [...prev, day]));

  const maxUntil = anchorDate ? maxSeriesUntil(anchorDate) : undefined;
  const athleteResults = preview?.athletes ?? [];
  const countOf = (status: string) =>
    athleteResults.reduce((sum, a) => sum + a.items.filter((item) => item.status === status).length, 0);
  const toBook = countOf('book');
  const fullCount = countOf('full');
  const alreadyCount = countOf('already_booked');
  const bookStarts = athleteResults
    .flatMap((a) => a.items.filter((item) => item.status === 'book').map((item) => item.startTime))
    .sort();
  const multi = selected.length > 1;
  const canConfirm = Boolean(step === 'setup' && preview && !previewLoading && toBook > 0 && !busy);

  const confirmSeries = async () => {
    if (!onSeriesConfirm || !canConfirm) return;
    setConfirming(true);
    try {
      await onSeriesConfirm({ userIds: selectedIds, weekdays, untilDate });
    } catch {
      // Parent shows the error toast; keep the sheet open to retry.
    } finally {
      setConfirming(false);
    }
  };

  const shortcuts: { label: string; date: string }[] = anchorDate
    ? WEEK_SHORTCUTS.map((weeks) => ({
        label: t('{{n}} wk', { n: weeks }),
        date: addDaysToDateStr(anchorDate, 7 * weeks),
      }))
    : [];
  // "End of plan" only when every selected athlete's plan ends the same day.
  const planEnds = new Set(athleteResults.map((a) => a.planPeriodEnd));
  const planEnd = planEnds.size === 1 ? [...planEnds][0] : null;
  if (planEnd && planEnd >= anchorDate && (!maxUntil || planEnd <= maxUntil)) {
    shortcuts.push({ label: t('End of plan'), date: planEnd });
  }

  const fullText = (n: number) => (n === 1 ? t('1 full (skipped)') : t('{{count}} full (skipped)', { count: n }));
  const alreadyText = (n: number) => (n === 1 ? t('1 already booked') : t('{{count}} already booked', { count: n }));

  const warningText = (warning: NonNullable<(typeof athleteResults)[number]['planWarning']>) =>
    warning.kind === 'weekly'
      ? warning.weeksOver === 1
        ? t('Goes over the {{limit}} per week plan limit in 1 week.', { limit: warning.limit })
        : t('Goes over the {{limit}} per week plan limit in {{weeks}} weeks.', { limit: warning.limit, weeks: warning.weeksOver })
      : t('Goes over the {{limit}} class plan limit by {{over}}.', { limit: warning.limit, over: warning.over });

  const classLine = seriesAnchor
    ? [
        seriesAnchor.classType,
        capitalizeFirst(formatWeekdayShort(anchorDate, lang)) + ' ' + formatDateShort(anchorDate, lang),
        getGymTimeLabel(seriesAnchor.startTime, timezone),
      ].join(' · ')
    : null;

  const fmtDay = (iso: string) => formatDateShort(getGymDateFromIso(iso, timezone), lang);
  const segment = (on: boolean) =>
    `flex-1 h-10 rounded-lg text-sm font-semibold transition-colors ${
      on ? 'bg-pits-surface-elevated text-pits-text shadow-sm' : 'text-pits-dim hover:text-pits-text'
    }`;

  return (
    <div
      className="fixed inset-0 z-[80] flex items-end sm:items-center justify-center bg-pits-background/60 sm:p-4 backdrop-blur-sm"
      onClick={() => !busy && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="add-athlete-title"
        className="bg-pits-surface-elevated border border-pits-edge rounded-t-3xl sm:rounded-2xl shadow-2xl w-full sm:max-w-md overflow-hidden flex flex-col h-[92dvh] sm:h-auto sm:max-h-[85vh]"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="shrink-0 border-b border-pits-edge">
          <div className="sm:hidden flex justify-center pt-2" aria-hidden>
            <span className="h-1 w-10 rounded-full bg-pits-edge" />
          </div>
          <div className="px-4 pt-2 pb-3 sm:p-5 flex items-center gap-2">
            {step === 'setup' && (
              <button
                type="button"
                onClick={() => setSetupOpen(false)}
                disabled={busy}
                aria-label={t('Back')}
                className="-ml-2 h-11 w-11 inline-flex items-center justify-center rounded-lg text-pits-dim hover:text-pits-text hover:bg-pits-surface-muted disabled:opacity-40"
              >
                <ChevronLeft size={22} />
              </button>
            )}
            <div className="min-w-0 flex-1">
              <h3 id="add-athlete-title" className="text-lg font-bold text-pits-text leading-tight">
                {t('Add Athlete')}
              </h3>
              {classLine && <p className="text-xs text-pits-dim mt-0.5 truncate">{classLine}</p>}
            </div>
            <button
              type="button"
              onClick={onClose}
              disabled={busy}
              aria-label={t('Close')}
              className="-mr-2 h-11 w-11 inline-flex items-center justify-center rounded-lg hover:bg-pits-surface-muted text-pits-dim hover:text-pits-text transition-colors disabled:opacity-40"
            >
              <X size={20} />
            </button>
          </div>

          {canRepeat && (
            <div className="px-4 pb-3 sm:px-5">
              <div role="tablist" aria-label={t('Book every week')} className="flex gap-1 p-1 rounded-xl bg-pits-surface-muted border border-pits-edge">
                <button type="button" role="tab" aria-selected={!repeat} onClick={() => switchMode(false)} disabled={busy} className={segment(!repeat)}>
                  {t('This class')}
                </button>
                <button type="button" role="tab" aria-selected={repeat} onClick={() => switchMode(true)} disabled={busy} className={segment(repeat)}>
                  {t('Every week')}
                </button>
              </div>
            </div>
          )}
        </div>

        {step === 'pick' ? (
          <>
            <div className="shrink-0 px-4 py-3 sm:px-5">
              <div className="relative">
                <Search className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-pits-dim" size={16} />
                <input
                  type="search"
                  placeholder={t('Search by name...')}
                  value={searchTerm}
                  onChange={(e) => setSearchTerm(e.target.value)}
                  aria-label={t('Search by name...')}
                  data-testid="add-athlete-search"
                  className="w-full h-12 sm:h-11 pl-9 pr-3 bg-pits-surface-muted border border-pits-edge rounded-xl text-base sm:text-sm text-pits-text placeholder:text-pits-dim focus:ring-2 focus:ring-pits-primary/40 focus:border-pits-primary outline-none transition-all"
                  autoFocus={focusSearch}
                />
              </div>
              {repeat && (
                <p className="mt-2 text-xs text-pits-dim">
                  {atCap
                    ? t('Up to {{count}} at a time.', { count: MAX_SERIES_ATHLETES })
                    : t('Pick who to book every week.')}
                </p>
              )}
            </div>

            <div
              className={`overflow-y-auto overscroll-contain flex-1 px-2 ${
                repeat ? 'pb-2' : 'pb-[max(0.5rem,env(safe-area-inset-bottom))]'
              }`}
            >
              {loading ? (
                <div className="p-8 flex flex-col items-center text-pits-dim">
                  <Loader2 size={24} className="animate-spin mb-2" />
                  <span className="text-sm">{t('Loading members...')}</span>
                </div>
              ) : filtered.length === 0 ? (
                <div className="p-8 text-center text-pits-dim text-sm">
                  {available.length === 0
                    ? t('Everyone is already in this class.')
                    : t('No one matches "{{term}}".', { term: searchTerm.trim() })}
                </div>
              ) : (
                <ul className="divide-y divide-pits-edge/60 sm:divide-y-0 sm:space-y-1">
                  {filtered.map((member) => {
                    const rowBusy = adding && pickedId === member.id;
                    const isSelected = repeat && selectedIds.includes(member.id);
                    return (
                      <li key={member.id}>
                        <button
                          type="button"
                          onClick={() => pick(member.id)}
                          data-testid="add-athlete-option"
                          data-user-id={member.id}
                          disabled={busy || (repeat && atCap && !isSelected)}
                          aria-pressed={repeat ? isSelected : undefined}
                          className="w-full min-h-14 flex items-center gap-3 px-3 py-2 sm:rounded-lg sm:border sm:border-transparent hover:bg-pits-surface-muted sm:hover:border-pits-edge active:bg-pits-surface-muted transition-colors text-left disabled:opacity-50"
                        >
                          <Avatar member={member} />
                          <div className="flex-1 min-w-0">
                            <p className="font-semibold text-pits-text text-sm truncate">{member.full_name}</p>
                            {!member.is_solvent && (
                              <span className="text-xs font-semibold text-pits-warning">{t('Payment pending')}</span>
                            )}
                          </div>
                          {rowBusy ? (
                            <Loader2 size={18} className="animate-spin text-pits-dim shrink-0" />
                          ) : repeat ? (
                            <span
                              aria-hidden
                              className={`w-6 h-6 rounded-full border-2 inline-flex items-center justify-center shrink-0 transition-colors ${
                                isSelected ? 'bg-pits-primary border-pits-primary text-pits-dark-text' : 'border-pits-edge'
                              }`}
                            >
                              {isSelected && <Check size={14} strokeWidth={3} />}
                            </span>
                          ) : (
                            <UserPlus size={18} className="text-pits-primary shrink-0" />
                          )}
                        </button>
                      </li>
                    );
                  })}
                </ul>
              )}
            </div>

            {repeat && (
              <div className="shrink-0 border-t border-pits-edge bg-pits-surface-elevated px-4 pt-3 sm:px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] flex items-center gap-3">
                {selectedIds.length > 0 && (
                  <button
                    type="button"
                    onClick={() => setSelectedIds([])}
                    className="h-12 px-3 rounded-xl text-sm font-semibold text-pits-dim hover:text-pits-text"
                  >
                    {t('Clear')}
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => setSetupOpen(true)}
                  disabled={selectedIds.length === 0}
                  className="flex-1 h-12 rounded-xl bg-pits-primary text-pits-dark-text text-base sm:text-sm font-bold hover:bg-pits-primary-dark disabled:opacity-40"
                >
                  {selectedIds.length === 0
                    ? t('Pick who to book every week.')
                    : t('Next ({{count}})', { count: selectedIds.length })}
                </button>
              </div>
            )}
          </>
        ) : step === 'setup' ? (
          <>
            <div className="overflow-y-auto overscroll-contain flex-1 px-4 py-4 sm:px-5 space-y-5">
              {/* Who */}
              <section aria-label={t('Athletes')}>
                <ul className="flex flex-wrap gap-2">
                  {selected.map((member) => (
                    <li
                      key={member.id}
                      className="inline-flex items-center gap-2 max-w-full h-10 pl-1 pr-1 rounded-full border border-pits-edge bg-pits-surface-muted"
                    >
                      <Avatar member={member} size="sm" />
                      <span className="text-sm font-semibold text-pits-text truncate">{member.full_name}</span>
                      <button
                        type="button"
                        onClick={() => unselect(member.id)}
                        disabled={busy}
                        aria-label={t('Remove {{name}}', { name: member.full_name })}
                        className="h-8 w-8 inline-flex items-center justify-center rounded-full text-pits-dim hover:text-pits-text hover:bg-pits-surface-elevated disabled:opacity-40"
                      >
                        <X size={14} />
                      </button>
                    </li>
                  ))}
                  {!atCap && (
                    <li>
                      <button
                        type="button"
                        onClick={() => setSetupOpen(false)}
                        disabled={busy}
                        className="inline-flex items-center gap-1.5 h-10 px-4 rounded-full border border-dashed border-pits-edge text-sm font-semibold text-pits-info hover:bg-pits-surface-muted disabled:opacity-40"
                      >
                        <Plus size={14} /> {t('Add')}
                      </button>
                    </li>
                  )}
                </ul>
              </section>

              {/* Days */}
              <section aria-labelledby="series-days-label">
                <div className="flex items-baseline justify-between gap-2 mb-2">
                  <h4 id="series-days-label" className="text-sm font-bold text-pits-text">{t('Days')}</h4>
                  <span className="text-xs text-pits-dim truncate">{t('Same {session} type and time.')}</span>
                </div>
                <div className="grid grid-cols-7 gap-1.5" role="group" aria-labelledby="series-days-label">
                  {WEEK.map((day) => {
                    const on = weekdays.includes(day.value);
                    return (
                      <button
                        key={day.value}
                        type="button"
                        aria-pressed={on}
                        onClick={() => toggleDay(day.value)}
                        disabled={busy}
                        className={`h-12 rounded-xl text-xs font-bold border transition-colors ${
                          on
                            ? 'bg-pits-primary border-pits-primary text-pits-dark-text'
                            : 'bg-pits-surface-elevated border-pits-edge text-pits-dim hover:text-pits-text'
                        }`}
                      >
                        {capitalizeFirst(formatWeekdayShort(day.sample, lang)).slice(0, 3)}
                      </button>
                    );
                  })}
                </div>
              </section>

              {/* Until */}
              <section>
                <label htmlFor="series-until" className="block text-sm font-bold text-pits-text mb-2">
                  {t('Until')}
                </label>
                <input
                  id="series-until"
                  type="date"
                  min={anchorDate}
                  max={maxUntil}
                  value={untilDate}
                  onChange={(e) => setUntilDate(e.target.value)}
                  disabled={busy}
                  className="w-full h-12 px-3 bg-pits-surface-muted border border-pits-edge rounded-xl text-base sm:text-sm text-pits-text focus:ring-2 focus:ring-pits-primary/40 focus:border-pits-primary outline-none"
                />
                <div className="mt-2 -mx-4 px-4 sm:mx-0 sm:px-0 flex gap-2 overflow-x-auto [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
                  {shortcuts.map((shortcut) => {
                    const on = untilDate === shortcut.date;
                    return (
                      <button
                        key={shortcut.label}
                        type="button"
                        onClick={() => setUntilDate(shortcut.date)}
                        disabled={busy}
                        aria-pressed={on}
                        className={`shrink-0 h-9 px-4 rounded-full text-xs font-semibold border transition-colors ${
                          on
                            ? 'bg-pits-primary border-pits-primary text-pits-dark-text'
                            : 'bg-pits-surface-elevated border-pits-edge text-pits-dim hover:text-pits-text'
                        }`}
                      >
                        {shortcut.label}
                      </button>
                    );
                  })}
                </div>
              </section>

              {/* Preview */}
              <section aria-live="polite" className="rounded-2xl border border-pits-edge p-4 min-h-24">
                {weekdays.length === 0 ? (
                  <p className="text-sm text-pits-dim">{t('Pick at least one day.')}</p>
                ) : previewLoading ? (
                  <p className="text-sm text-pits-dim inline-flex items-center gap-2">
                    <Loader2 size={16} className="animate-spin" /> {t('Checking classes...')}
                  </p>
                ) : previewError ? (
                  <p className="text-sm font-semibold text-pits-danger">{t('Could not load the classes. Try again.')}</p>
                ) : preview ? (
                  <div className="space-y-3">
                    <div className="flex items-center gap-3">
                      <CalendarCheck size={20} className="text-pits-primary shrink-0" aria-hidden />
                      <div className="min-w-0">
                        <p className="text-base font-bold text-pits-text">
                          {toBook === 0
                            ? t('No new classes to book.')
                            : toBook === 1
                              ? t('1 class to book')
                              : t('{{count}} classes to book', { count: toBook })}
                        </p>
                        {toBook > 0 && (
                          <p className="text-xs text-pits-dim">
                            {t('{{first}} to {{last}}', {
                              first: fmtDay(bookStarts[0]),
                              last: fmtDay(bookStarts[bookStarts.length - 1]),
                            })}
                          </p>
                        )}
                      </div>
                    </div>

                    {multi ? (
                      <ul className="divide-y divide-pits-edge/60 -mx-1">
                        {athleteResults.map((athlete) => {
                          const member = memberById.get(athlete.userId);
                          const count = (status: string) => athlete.items.filter((i) => i.status === status).length;
                          const extra = [
                            count('full') > 0 ? fullText(count('full')) : null,
                            count('already_booked') > 0 ? alreadyText(count('already_booked')) : null,
                          ].filter(Boolean);
                          return (
                            <li key={athlete.userId} className="px-1 py-2">
                              <div className="flex items-baseline justify-between gap-2">
                                <span className="text-sm font-semibold text-pits-text truncate">{member?.full_name}</span>
                                <span className="text-sm font-bold text-pits-text shrink-0">{count('book')}</span>
                              </div>
                              {extra.length > 0 && <p className="text-xs text-pits-dim">{extra.join(' · ')}</p>}
                              {athlete.overdue && (
                                <p className="mt-1 flex items-start gap-1.5 text-xs font-semibold text-pits-danger">
                                  <AlertTriangle size={13} className="shrink-0 mt-px" aria-hidden />
                                  <span>{t('Overdue: the app would block their bookings.')}</span>
                                </p>
                              )}
                              {athlete.planWarning && (
                                <p className="mt-1 flex items-start gap-1.5 text-xs font-semibold text-pits-warning">
                                  <AlertTriangle size={13} className="shrink-0 mt-px" aria-hidden />
                                  <span>{warningText(athlete.planWarning)}</span>
                                </p>
                              )}
                            </li>
                          );
                        })}
                      </ul>
                    ) : (
                      <>
                        {(fullCount > 0 || alreadyCount > 0) && (
                          <p className="text-xs text-pits-dim">
                            {[
                              fullCount > 0 ? fullText(fullCount) : null,
                              alreadyCount > 0 ? alreadyText(alreadyCount) : null,
                            ]
                              .filter(Boolean)
                              .join(' · ')}
                          </p>
                        )}
                        {athleteResults[0]?.overdue && (
                          <div className="flex items-start gap-2 rounded-xl bg-pits-danger-soft px-3 py-2 text-xs font-semibold text-pits-danger">
                            <AlertTriangle size={14} className="shrink-0 mt-px" aria-hidden />
                            <span>{t('Overdue: the app would block their bookings.')}</span>
                          </div>
                        )}
                        {athleteResults[0]?.planWarning && (
                          <div className="flex items-start gap-2 rounded-xl bg-pits-warning-soft px-3 py-2 text-xs font-semibold text-pits-warning">
                            <AlertTriangle size={14} className="shrink-0 mt-px" aria-hidden />
                            <span>{warningText(athleteResults[0].planWarning)}</span>
                          </div>
                        )}
                      </>
                    )}
                  </div>
                ) : null}
              </section>
            </div>

            <div className="shrink-0 border-t border-pits-edge bg-pits-surface-elevated px-4 pt-3 sm:px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))]">
              <button
                type="button"
                onClick={() => void confirmSeries()}
                disabled={!canConfirm}
                className="w-full h-12 inline-flex items-center justify-center gap-2 rounded-xl bg-pits-primary text-pits-dark-text text-base sm:text-sm font-bold hover:bg-pits-primary-dark disabled:opacity-40"
              >
                {confirming && <Loader2 size={18} className="animate-spin" />}
                {toBook === 0
                  ? t('Book')
                  : multi
                    ? toBook === 1
                      ? t('Book 1 class for {{athletes}} {members}', { athletes: selected.length })
                      : t('Book {{count}} classes for {{athletes}} {members}', { count: toBook, athletes: selected.length })
                    : toBook === 1
                      ? t('Book 1 class')
                      : t('Book {{count}} classes', { count: toBook })}
              </button>
            </div>
          </>
        ) : null}
      </div>
    </div>
  );
}
