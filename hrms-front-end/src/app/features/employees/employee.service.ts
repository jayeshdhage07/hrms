import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query, Saved } from '../../shared/listing';

export interface AssignmentEdit {
  locationId: number; departmentId: number; designationId: number;
  employmentType: string; managerId: number | null; gradeId: number | null;
}
interface Assignment extends AssignmentEdit {
  locationName: string; departmentName: string; designationName: string; managerName: string | null;
}
export interface HistoryEntry extends Assignment { employmentHistoryId: number; effectiveFrom: string }
export interface Employee extends Assignment {
  employeeId: number; employeeCode: string; firstName: string; lastName: string; workEmail: string;
  dateOfJoining: string; dateOfExit: string | null; rowVer: string;
}
export interface EmployeeEdit extends AssignmentEdit {
  employeeCode: string; firstName: string; lastName: string; workEmail: string;
  dateOfJoining?: string; dateOfBirth?: string; gender?: string; effectiveFrom?: string | null; rowVer?: string;
}
export interface Identity { gender: string; dateOfBirth: string; rowVer: string }
interface Dated { effectiveFrom: string; effectiveTo: string | null; id?: number; rowVer?: string }
export interface Bank extends Dated { bankName: string; ifsc: string; account: string | null }
export interface Statutory extends Dated { pan: string | null; uan: string | null; esi: string | null; aadhaarLast4: string | null }

@Injectable({ providedIn: 'root' })
export class EmployeeService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl + '/employees';
  list(params: Query) { return this.http.get<Page<Employee>>(this.base, { params }); }
  get(id: number | 'me') { return this.http.get<Employee>(this.base + '/' + id); }
  save(edit: EmployeeEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + '/' + id, edit) : this.http.post<Saved>(this.base, edit);
  }
  retire(row: Employee) {
    return this.http.delete<void>(this.base + '/' + row.employeeId, { body: { rowVer: row.rowVer } });
  }
  history(id: number, params: Query) {
    return this.http.get<Page<HistoryEntry>>(this.base + '/' + id + '/history', { params });
  }
  addHistory(id: number, entry: AssignmentEdit & { effectiveFrom: string }) {
    return this.http.post<Saved>(this.base + '/' + id + '/history', entry);
  }
  identity(id: number) { return this.http.get<Identity>(this.base + '/' + id + '/identity'); }
  saveIdentity(id: number, data: Identity) { return this.http.put<Saved>(this.base + '/' + id + '/identity', data); }
  bank(id: number, asOf: string) {
    return this.http.get<Bank>(this.base + '/' + id + '/bank', { params: { asOf } });
  }
  saveBank(id: number, data: Bank) { return this.http.put<Saved>(this.base + '/' + id + '/bank', data); }
  statutory(id: number, asOf: string) {
    return this.http.get<Statutory>(this.base + '/' + id + '/statutory', { params: { asOf } });
  }
  saveStatutory(id: number, data: Statutory) {
    return this.http.put<Saved>(this.base + '/' + id + '/statutory', data);
  }
}
