import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query, Saved } from '../../shared/listing';

export interface ShiftRow {
  id: number; code: string; name: string; startTime: string; endTime: string; endsNextDay: boolean; weeklyOffMask: number | null; isActive: boolean; rowVer: string;
}
export interface AssignmentRow {
  id: number; employeeId: number; employeeCode: string; shiftId: number; name: string; effectiveFrom: string; effectiveTo: string | null; isActive: boolean; rowVer: string;
}
export interface ShiftEdit {
  code: string; name: string; startTime: string; endTime: string; endsNextDay: boolean; weeklyOffMask: number | null; isActive: boolean; rowVer?: string | null;
}
export interface AssignmentEdit {
  employeeId: number; shiftId: number; effectiveFrom: string; effectiveTo: string | null; isActive: boolean; rowVer?: string | null;
}
export interface CalendarRow {
  id: number; locationId: number; locationName: string; name: string; effectiveFrom: string; effectiveTo: string | null; isActive: boolean; rowVer: string;
}
export interface HolidayRow {
  id: number; holidayCalendarId: number; locationName: string; holidayDate: string; name: string; isActive: boolean; rowVer: string;
}
export interface CalendarEdit {
  locationId: number; name: string; effectiveFrom: string; effectiveTo: string | null; isActive: boolean; rowVer?: string | null;
}
export interface HolidayEdit {
  holidayCalendarId: number; holidayDate: string; name: string; isActive: boolean; rowVer?: string | null;
}
export interface DayRow {
  employeeId: number; employeeCode: string; workDate: string; shiftName: string | null; inUtc: string | null; outUtc: string | null; workedMinutes: number; leaveDays: number; status: string; isLocked: boolean;
}
export interface PunchRow {
  id: number; employeeCode: string; workDate: string; atUtc: string; direction: string; source: string; deviceId: string | null;
}
export interface CorrectionRow {
  id: number; employeeId: number; employeeCode: string; workDate: string; inUtc: string; outUtc: string; status: string; reason: string; rowVer: string;
}
export interface LockRow {
  id: number; monthStart: string; isLocked: boolean; payrollUsed: boolean; unlockReason: string | null; rowVer: string;
}
export interface CorrectionEdit {
  workDate: string; inLocal: string; outLocal: string; reason: string;
}
export interface PeriodEdit {
  month: string;
}
export interface UnlockEdit {
  rowVer: string; reason: string;
}
export interface TimeVersion {
  rowVer: string;
}
export interface TypeRow {
  id: number; code: string; name: string; isPaid: boolean; isActive: boolean; rowVer: string;
}
export interface PolicyRow {
  id: number; locationId: number; locationName: string; leaveTypeId: number; name: string; effectiveFrom: string; effectiveTo: string | null; yearStartMonth: number; frequency: string; annualDays: number; prorate: boolean; eligibilityDays: number; carryLimit: number; allowHalf: boolean; sandwich: boolean; negativeLimit: number; minDays: number; maxDays: number; rowVer: string;
}
export interface LedgerRow {
  id: number; employeeCode: string; name: string; entryDate: string; kind: string; amount: number; leaveRequestId: number | null; reason: string | null;
}
export interface BalanceRow {
  employeeId: number; employeeCode: string; leaveTypeId: number; name: string; balance: number; available: number;
}
export interface LeaveRow {
  id: number; employeeId: number; employeeCode: string; name: string; fromDate: string; toDate: string; portion: string; units: number; status: string; reason: string; rowVer: string;
}
export interface TeamRow {
  employeeId: number; employeeCode: string; firstName: string; lastName: string; workDate: string; isHoliday: boolean; isOff: boolean | null; morning: boolean; afternoon: boolean;
}
export interface TypeEdit {
  code: string; name: string; isPaid: boolean; isActive: boolean; rowVer?: string | null;
}
export interface PolicyEdit {
  locationId: number; leaveTypeId: number; effectiveFrom: string; effectiveTo: string | null; yearStartMonth: number; frequency: string; annualDays: number; prorate: boolean; eligibilityDays: number; carryLimit: number; allowHalf: boolean; sandwich: boolean; negativeLimit: number; minDays: number; maxDays: number;
}
export interface CloseEdit {
  rowVer: string; effectiveTo: string;
}
export interface AdjustmentEdit {
  employeeId: number; leaveTypeId: number; entryDate: string; amount: number; reason: string;
}
export interface LeaveEdit {
  leaveTypeId: number; fromDate: string; toDate: string; portion: string; reason: string;
}
export interface Mapping { employeeColumn: string; timeColumn: string; directionColumn: string; deviceColumn: string }
export interface ImportResult { committed: boolean; lines: { lineNumber: number; outcome: string }[] }

export interface CalendarCount { workDate:string; people:number; onLeave:number; holidays:number; weeklyOffs:number }
export interface Resources {
  'leave/calendar/summary': CalendarCount;
  'shifts': ShiftRow;
  'shift-assignments': AssignmentRow;
  'holiday-calendars': CalendarRow;
  'holidays': HolidayRow;
  'attendance/days': DayRow;
  'attendance/punches': PunchRow;
  'attendance/regularisations': CorrectionRow;
  'attendance/approvals': CorrectionRow;
  'attendance/locks': LockRow;
  'leave/types': TypeRow;
  'leave/policies': PolicyRow;
  'leave/ledger': LedgerRow;
  'leave/balances': BalanceRow;
  'leave/requests': LeaveRow;
  'leave/approvals': LeaveRow;
  'leave/calendar': TeamRow;
}
export type Resource = keyof Resources;
export type TimeRow = Resources[Resource];

@Injectable({ providedIn: 'root' })
export class TimeService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl + '/';

  list<K extends Resource>(key: K, params: Query) {
    return this.http.get<Page<Resources[K]>>(this.base + key, { params });
  }

  punch(direction: 'in' | 'out') {
    return this.http.post<void>(this.base + 'attendance/check-' + direction, {});
  }

  importFile(csv: string, mapping: Mapping, commit: boolean) {
    return this.http.post<ImportResult>(this.base + 'attendance/imports', { csv, ...mapping, commit });
  }

  shiftShift(body: ShiftEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + 'shifts/' + id, body) :
      this.http.post<Saved>(this.base + 'shifts', body);
  }

  shiftAssignment(body: AssignmentEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + 'shift-assignments/' + id, body) :
      this.http.post<Saved>(this.base + 'shift-assignments', body);
  }

  holidayCalendar(body: CalendarEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + 'holiday-calendars/' + id, body) :
      this.http.post<Saved>(this.base + 'holiday-calendars', body);
  }

  holidayHoliday(body: HolidayEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + 'holidays/' + id, body) :
      this.http.post<Saved>(this.base + 'holidays', body);
  }

  attendanceCorrect(body: CorrectionEdit) {
    return this.http.post<void>(this.base + 'attendance/regularisations', body);
  }

  attendanceLock(body: PeriodEdit) {
    return this.http.post<Saved>(this.base + 'attendance/locks', body);
  }

  attendanceUnlock(body: UnlockEdit, id: number) {
    return this.http.post<void>(this.base + 'attendance/locks/' + id + '/unlock', body);
  }

  attendanceApprove(body: TimeVersion, id: number) {
    return this.http.post<void>(this.base + 'attendance/regularisations/' + id + '/approve', body);
  }

  attendanceReject(body: TimeVersion, id: number) {
    return this.http.post<void>(this.base + 'attendance/regularisations/' + id + '/reject', body);
  }

  leaveType(body: TypeEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + 'leave/types/' + id, body) :
      this.http.post<Saved>(this.base + 'leave/types', body);
  }

  leavePolicy(body: PolicyEdit) {
    return this.http.post<Saved>(this.base + 'leave/policies', body);
  }

  leaveClose(body: CloseEdit, id: number) {
    return this.http.post<void>(this.base + 'leave/policies/' + id + '/close', body);
  }

  leaveAccrue(body: PeriodEdit) {
    return this.http.post< { posted: number }>(this.base + 'leave/accruals', body);
  }

  leaveAdjust(body: AdjustmentEdit) {
    return this.http.post<void>(this.base + 'leave/adjustments', body);
  }

  leaveApply(body: LeaveEdit) {
    return this.http.post<Saved>(this.base + 'leave/requests', body);
  }

  leaveApprove(body: TimeVersion, id: number) {
    return this.http.post<void>(this.base + 'leave/requests/' + id + '/approve', body);
  }

  leaveReject(body: TimeVersion, id: number) {
    return this.http.post<void>(this.base + 'leave/requests/' + id + '/reject', body);
  }

  leaveCancel(body: TimeVersion, id: number) {
    return this.http.post<void>(this.base + 'leave/requests/' + id + '/cancel', body);
  }
}
