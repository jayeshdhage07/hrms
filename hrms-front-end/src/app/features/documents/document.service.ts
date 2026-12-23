import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query, Saved } from '../../shared/listing';

export interface FileInfo {
  employeeDocumentId: number; documentType: string; versionNumber: number;
  isIdentity: boolean; releasedToEmployee: boolean; createdAtUtc: string; rowVer: string;
}

@Injectable({ providedIn: 'root' })
export class DocumentService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl;
  list(id: number, params: Query) {
    return this.http.get<Page<FileInfo>>(this.base + '/employees/' + id + '/documents', { params });
  }
  upload(id: number, data: FormData) {
    return this.http.post<Saved>(this.base + '/employees/' + id + '/documents', data);
  }
  download(id: number) {
    return this.http.get(this.base + '/documents/' + id + '/content', { responseType: 'blob' });
  }
  retire(record: FileInfo) {
    return this.http.delete<void>(this.base + '/documents/' + record.employeeDocumentId, { body: { rowVer: record.rowVer } });
  }
}
