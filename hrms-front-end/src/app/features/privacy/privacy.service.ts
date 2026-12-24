import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page } from '../../shared/listing';

export interface Notice {
  version: string;
  text: string | null;
  contact: string | null;
  responseDays: number | null;
  optionalPurpose: string | null;
}
export interface PrivacyCase {
  caseId: number;
  userId: number;
  kind: string;
  policyVersion: string;
  purpose: string | null;
  stage: string;
  dueDate: string | null;
  createdAtUtc: string;
  rowVer: string;
}

@Injectable({providedIn:'root'})
export class PrivacyService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl + '/privacy/';
  notice() { return this.http.get<Notice>(this.base + 'notice'); }
  list(queue: boolean, pageNumber: number) {
    return this.http.get<Page<PrivacyCase>>(this.base + (queue ? 'queue' : 'requests'), {params: {pageNumber, pageSize: 20}});
  }
  open(queue: boolean, kind: string, recordGroup: string | null, reviewDate: string | null, noticeVersion: string | undefined) {
    return this.http.post<number>(this.base + (queue ? 'queue' : 'requests'), {kind, recordGroup, reviewDate, noticeVersion});
  }
  decide(row: PrivacyCase, stage: string) {
    return this.http.post<void>(this.base + 'queue/' + row.caseId, {stage, rowVer: row.rowVer});
  }
}
