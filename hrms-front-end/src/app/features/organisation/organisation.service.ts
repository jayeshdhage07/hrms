import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query, Saved } from '../../shared/listing';

export type MasterKind = 'locations' | 'departments' | 'designations';
export interface MasterEdit {
  code: string; name: string; city?: string; stateCode?: string; isActive: boolean; rowVer?: string;
}
export interface MasterRow extends MasterEdit, Omit<Saved, 'rowVer'> { rowVer: string }

@Injectable({ providedIn: 'root' })
export class OrganisationService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl + '/';
  list(kind: MasterKind, params: Query) {
    return this.http.get<Page<MasterRow>>(this.base + kind, { params });
  }
  save(kind: MasterKind, data: MasterEdit, id?: number) {
    return id ? this.http.patch<Saved>(this.base + kind + '/' + id, data)
      : this.http.post<Saved>(this.base + kind, data);
  }
}
