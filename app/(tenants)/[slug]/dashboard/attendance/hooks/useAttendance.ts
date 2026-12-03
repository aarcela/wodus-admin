import { useState, useEffect, useCallback, useRef } from 'react';
import { getGymDate } from '@/lib/utils/date';
import { classService } from '@/lib/services/classService';
import { guestService, GuestBooking } from '@/lib/services/guestService';
import { Booking, ClassSession, BookingStatus } from '@/lib/types/gym';
import { useToast } from '@/components/Toast';
import { useLanguage } from '@/components/LanguageContext';
import { useTenant } from '@/components/TenantContext';

/** `initial` comes from `?date=YYYY-MM-DD&class=<id>` (e.g. Schedule → Take attendance). */
export function useAttendance(initial?: { date?: string | null; classId?: string | null }) {
  const { toast } = useToast();
  const { t } = useLanguage();
  const { timezone } = useTenant();
  
  // State
  const [date, setDate] = useState('');
  const [classes, setClasses] = useState<ClassSession[]>([]);
  const [selectedClassId, setSelectedClassId] = useState<string | null>(null);
  const [roster, setRoster] = useState<Booking[]>([]);
  const [guestRoster, setGuestRoster] = useState<GuestBooking[]>([]);
  const [loadingClasses, setLoadingClasses] = useState(false);
  const [loadingRoster, setLoadingRoster] = useState(false);
  const [searchTerm, setSearchTerm] = useState('');

  // Initial date setup
  const initialRef = useRef(initial);
  useEffect(() => {
    const wanted = initialRef.current?.date;
    setDate(wanted && /^\d{4}-\d{2}-\d{2}$/.test(wanted) ? wanted : getGymDate(new Date(), timezone));
  }, [timezone]);

  // 1. Fetch Classes for selected Date
  const fetchClasses = useCallback(async (selectedDate: string) => {
    if (!selectedDate) return;
    
    setLoadingClasses(true);
    setSelectedClassId(null);
    setRoster([]);
    setGuestRoster([]);
    
    try {
      const data = await classService.getClassesByDate(selectedDate, timezone);
      setClasses(data);

      if (data.length === 0) return;

      // Opened for a specific class: select it once, then behave as usual.
      const wantedClass = initialRef.current?.classId;
      if (wantedClass && data.some((cls) => cls.id === wantedClass)) {
        initialRef.current = undefined;
        setSelectedClassId(wantedClass);
        return;
      }

      // Today: closest class to now. Other days: first class, so roster is ready.
      const todayStr = getGymDate(new Date(), timezone);
      if (selectedDate === todayStr) {
        const now = new Date();
        let closestId = data[0].id;
        let minDiff = Infinity;

        data.forEach(cls => {
          const diff = Math.abs(new Date(cls.start_time).getTime() - now.getTime());
          if (diff < minDiff) {
            minDiff = diff;
            closestId = cls.id;
          }
        });
        setSelectedClassId(closestId);
      } else {
        setSelectedClassId(data[0].id);
      }
    } catch (error) {
      console.error('Fetch classes error:', error);
      toast(t('Failed to load classes'), 'error');
    } finally {
      setLoadingClasses(false);
    }
  }, [toast, t, timezone]);

  useEffect(() => {
    fetchClasses(date);
  }, [date, fetchClasses]);

  // 2. Fetch Roster when a class is selected
  const fetchRoster = useCallback(async (classId: string) => {
    setLoadingRoster(true);
    try {
      const [bookingsResult, guestsResult] = await Promise.allSettled([
        classService.getRoster(classId),
        guestService.listForClass(classId),
      ]);

      if (bookingsResult.status === 'fulfilled') {
        setRoster(bookingsResult.value);
      } else {
        console.error('Fetch roster error:', bookingsResult.reason);
        setRoster([]);
        toast(t('Failed to load roster'), 'error');
      }

      if (guestsResult.status === 'fulfilled') {
        setGuestRoster(guestsResult.value);
      } else {
        console.error('Fetch guest roster error:', guestsResult.reason);
        setGuestRoster([]);
        // Don't block member roster on guest failures.
      }
    } finally {
      setLoadingRoster(false);
    }
  }, [toast, t]);

  useEffect(() => {
    if (selectedClassId) {
      fetchRoster(selectedClassId);
    }
  }, [selectedClassId, fetchRoster]);

  const updateClassBookingCount = (classId: string, delta: number) => {
    setClasses(prev => prev.map(c => {
      if (c.id !== classId) return c;
      const current = c.bookings[0]?.count || 0;
      return { ...c, bookings: [{ count: Math.max(0, current + delta) }] };
    }));
  };

  const updateStatus = async (
    bookingId: string,
    newStatus: BookingStatus,
    options?: { override?: boolean }
  ) => {
    const previousRoster = [...roster];
    setRoster((prev: Booking[]) => prev.map((b: Booking) => 
      b.id === bookingId ? { ...b, status: newStatus } : b
    ));

    try {
      await classService.updateBookingStatus(bookingId, newStatus, options);
    } catch (error) {
      console.error(error);
      setRoster(previousRoster);
      const code = (error as { code?: string } | null)?.code;
      if (code === 'blocked_overdue') throw error;
      toast(t('Failed to update status'), 'error');
    }
  };

  const addAthlete = async (userId: string) => {
    if (!selectedClassId) return;

    const selectedClass = classes.find(c => c.id === selectedClassId);
    const count = selectedClass?.bookings[0]?.count ?? roster.length;
    if (selectedClass && count >= selectedClass.max_capacity) {
      toast(t('Class is at full capacity'), 'error');
      return;
    }

    try {
      const booking = await classService.createBooking(selectedClassId, userId);
      setRoster(prev => [...prev, booking]);
      updateClassBookingCount(selectedClassId, 1);
      toast(t('Athlete added to class'), 'success');
    } catch (error) {
      console.error(error);
      toast(error instanceof Error ? error.message : t('Failed to add athlete'), 'error');
      throw error;
    }
  };

  /** Books athletes into the selected class and its weekly repeats (skips full ones). */
  const addAthleteSeries = async (request: { userIds: string[]; weekdays: number[]; untilDate: string }) => {
    if (!selectedClassId) return;
    const classId = selectedClassId;
    try {
      const result = await classService.bookSeries({ classId, ...request, commit: true });
      const full = result.athletes.reduce(
        (sum, athlete) => sum + athlete.items.filter((item) => item.status === 'full').length,
        0,
      );
      const bookedText =
        result.booked === 1 ? t('Booked 1 class') : t('Booked {{count}} classes', { count: result.booked });
      const fullText =
        full === 0 ? '' : full === 1 ? t('1 full skipped') : t('{{count}} full skipped', { count: full });
      toast(fullText ? `${bookedText} · ${fullText}` : bookedText, 'success');
      const addedHere = result.athletes.filter((athlete) =>
        athlete.items.some((item) => item.classId === classId && item.status === 'book'),
      ).length;
      if (addedHere > 0) {
        updateClassBookingCount(classId, addedHere);
        void fetchRoster(classId);
      }
    } catch (error) {
      console.error(error);
      toast(t('Failed to add athlete'), 'error');
      throw error;
    }
  };

  /** Removes this booking and the athlete's following booked spots in the series. */
  const removeAthleteSeries = async (bookingId: string, weekdays: number[]) => {
    if (!selectedClassId) return;
    const classId = selectedClassId;
    const previousRoster = [...roster];
    setRoster(prev => prev.filter(b => b.id !== bookingId));
    try {
      const result = await classService.removeSeries({ bookingId, weekdays, commit: true });
      updateClassBookingCount(classId, -1);
      toast(
        result.removed === 1
          ? t('Removed from 1 class')
          : t('Removed from {{count}} classes', { count: result.removed }),
        'success',
      );
    } catch (error) {
      console.error(error);
      setRoster(previousRoster);
      toast(t('Failed to remove athlete'), 'error');
    }
  };

  const removeAthlete = async (bookingId: string) => {
    if (!selectedClassId) return;

    const previousRoster = [...roster];
    setRoster(prev => prev.filter(b => b.id !== bookingId));

    try {
      await classService.deleteBooking(bookingId);
      updateClassBookingCount(selectedClassId, -1);
      toast(t('Athlete removed from class'), 'success');
    } catch (error) {
      console.error(error);
      setRoster(previousRoster);
      toast(t('Failed to remove athlete'), 'error');
    }
  };

  const markRemaining = async (newStatus: Extract<BookingStatus, 'attended' | 'no_show'>) => {
    const pending = roster.filter(b => b.status === 'booked');
    // Guests have no plan, so they are never blocked; they count in "remaining" too.
    const pendingGuests = guestRoster.filter((g) => g.status === 'booked');
    const blocked = newStatus === 'attended'
      ? pending.filter((b) => b.payment?.checkin_blocked)
      : [];
    const toUpdate = pending.filter((b) => !blocked.some((blockedRow) => blockedRow.id === b.id));
    if (pending.length === 0 && pendingGuests.length === 0) {
      toast(t('All athletes are already marked as {{status}}', { status: t(newStatus) }), 'info');
      return;
    }
    const done = toUpdate.length + pendingGuests.length;
    if (done === 0) {
      toast(t('Skipped overdue check-ins', { done: 0, skipped: blocked.length }), 'info');
      return;
    }

    const previousRoster = [...roster];
    const previousGuests = [...guestRoster];
    const updateIds = new Set(toUpdate.map((b) => b.id));
    const guestIds = new Set(pendingGuests.map((g) => g.id));
    setRoster((prev: Booking[]) => prev.map((b: Booking) =>
      updateIds.has(b.id) ? { ...b, status: newStatus } : b
    ));
    setGuestRoster((prev) => prev.map((g) => (guestIds.has(g.id) ? { ...g, status: newStatus } : g)));
    // Missed guests stop taking a spot.
    if (selectedClassId && newStatus === 'no_show' && pendingGuests.length > 0) {
      updateClassBookingCount(selectedClassId, -pendingGuests.length);
    }

    try {
      await Promise.all([
        toUpdate.length > 0 ? classService.bulkUpdateStatus(toUpdate.map(b => b.id), newStatus) : Promise.resolve(),
        ...pendingGuests.map((g) => guestService.updateStatus(g.id, newStatus)),
      ]);
      if (blocked.length > 0) {
        toast(t('Skipped overdue check-ins', { done, skipped: blocked.length }), 'success');
      } else {
        toast(t('{{count}} athletes marked as {{status}}', { count: done, status: t(newStatus) }), 'success');
      }
    } catch (error) {
      console.error(error);
      setRoster(previousRoster); // Rollback
      setGuestRoster(previousGuests);
      if (selectedClassId && newStatus === 'no_show' && pendingGuests.length > 0) {
        updateClassBookingCount(selectedClassId, pendingGuests.length);
      }
      toast(t('Some updates may have failed'), 'error');
      // Partial success is possible; reload the real state.
      if (selectedClassId) void fetchRoster(selectedClassId);
    }
  };

  const nextDay = () => {
    const currentDate = new Date(`${date}T12:00:00Z`);
    currentDate.setUTCDate(currentDate.getUTCDate() + 1);
    setDate(currentDate.toISOString().split('T')[0]);
  };

  const prevDay = () => {
    const currentDate = new Date(`${date}T12:00:00Z`);
    currentDate.setUTCDate(currentDate.getUTCDate() - 1);
    setDate(currentDate.toISOString().split('T')[0]);
  };

  const updateGuestStatus = async (guestBookingId: string, newStatus: BookingStatus) => {
    const previous = [...guestRoster];
    const previousStatus = guestRoster.find((g) => g.id === guestBookingId)?.status;
    setGuestRoster((prev) =>
      prev.map((g) => (g.id === guestBookingId ? { ...g, status: newStatus } : g)),
    );

    // Capacity: booked/attended occupy; transitioning into/out of occupying statuses adjusts count.
    const wasOccupying = previousStatus === 'booked' || previousStatus === 'attended';
    const nowOccupying = newStatus === 'booked' || newStatus === 'attended';
    if (selectedClassId && wasOccupying !== nowOccupying) {
      updateClassBookingCount(selectedClassId, nowOccupying ? 1 : -1);
    }

    try {
      await guestService.updateStatus(guestBookingId, newStatus);
    } catch (error) {
      console.error(error);
      setGuestRoster(previous);
      if (selectedClassId && wasOccupying !== nowOccupying) {
        updateClassBookingCount(selectedClassId, wasOccupying ? 1 : -1);
      }
      toast(t('Failed to update status'), 'error');
    }
  };

  const addGuest = async (input: {
    fullName?: string;
    whatsapp?: string;
    instagram?: string;
    guestAthleteId?: string;
  }) => {
    if (!selectedClassId) return;
    const selectedClass = classes.find((c) => c.id === selectedClassId);
    const count = selectedClass?.bookings[0]?.count ?? roster.length + guestRoster.filter((g) => g.status === 'booked' || g.status === 'attended').length;
    if (selectedClass && count >= selectedClass.max_capacity) {
      toast(t('Class is at full capacity'), 'error');
      return;
    }
    try {
      const guest = await guestService.addToClass({ classId: selectedClassId, ...input });
      setGuestRoster((prev) => [...prev, guest]);
      updateClassBookingCount(selectedClassId, 1);
      toast(t('Guest added to class'), 'success');
    } catch (error) {
      console.error(error);
      toast(error instanceof Error ? error.message : t('Failed to add guest'), 'error');
      throw error;
    }
  };

  const removeGuest = async (guestBookingId: string) => {
    if (!selectedClassId) return;
    const previous = [...guestRoster];
    const removed = guestRoster.find((g) => g.id === guestBookingId);
    setGuestRoster((prev) => prev.filter((g) => g.id !== guestBookingId));
    try {
      await guestService.remove(guestBookingId);
      if (removed && (removed.status === 'booked' || removed.status === 'attended')) {
        updateClassBookingCount(selectedClassId, -1);
      }
      toast(t('Guest removed from class'), 'success');
    } catch (error) {
      console.error(error);
      setGuestRoster(previous);
      toast(t('Failed to remove guest'), 'error');
    }
  };

  // Filtered Roster
  const term = searchTerm.toLowerCase();
  const filteredRoster = roster.filter(b => 
    b.profiles.full_name.toLowerCase().includes(term)
  );
  const filteredGuestRoster = guestRoster.filter((g) =>
    g.full_name.toLowerCase().includes(term)
  );

  return {
    date,
    setDate,
    classes,
    loadingClasses,
    selectedClassId,
    setSelectedClassId,
    roster,
    guestRoster,
    loadingRoster,
    searchTerm,
    setSearchTerm,
    filteredRoster,
    filteredGuestRoster,
    updateStatus,
    updateGuestStatus,
    addAthlete,
    addAthleteSeries,
    removeAthleteSeries,
    addGuest,
    removeAthlete,
    removeGuest,
    markRemaining,
    nextDay,
    prevDay
  };
}
