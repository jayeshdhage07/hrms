import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Grant } from '../../core/auth/auth.service';

export interface Membership { roleId: number; name: string }
export interface Account {
  userId: number;
  email: string;
  employeeId: number | null;
  isActive: boolean;
  rowVer: string;
  memberships: Membership[];
}
export interface Role extends Membership { grants: Grant[]; rowVer: string }
export interface Permission { permissionId: number; code: string }
export interface Page<T> { total: number; items: T[] }
interface Created { id: number }

@Injectable()
export class AccessService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl;
  readonly pageSize = 20;

  private list<T>(path: string, pageNumber: number) {
    return this.http.get<Page<T>>(this.base + path, { params: { pageNumber, pageSize: this.pageSize } });
  }
  users(page: number) { return this.list<Account>('/users', page); }
  roles(page: number) { return this.list<Role>('/roles', page); }
  permissions(page: number) { return this.list<Permission>('/permissions', page); }
  user(id: number) { return this.http.get<Account>(this.base + '/users/' + id); }
  role(id: number) { return this.http.get<Role>(this.base + '/roles/' + id); }

  createUser(email: string, employeeId: number | null, password: string) {
    return this.http.post<Created>(this.base + '/users', { email, employeeId, password });
  }
  update(user: Account, isActive: boolean, employeeId: number | null) {
    return this.http.patch<void>(this.base + '/users/' + user.userId, { isActive, employeeId, rowVer: user.rowVer });
  }
  revoke(userId: number) {
    return this.http.post<void>(this.base + '/users/' + userId + '/revoke-sessions', {});
  }
  setRoles(user: Account, roleIds: number[]) {
    return this.http.put<void>(this.base + '/users/' + user.userId + '/roles', { roleIds, rowVer: user.rowVer });
  }
  createRole(name: string) { return this.http.post<Created>(this.base + '/roles', { name }); }
  setGrants(role: Role, grants: Grant[]) {
    return this.http.put<void>(this.base + '/roles/' + role.roleId + '/permissions', { grants, rowVer: role.rowVer });
  }
}
