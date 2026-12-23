import { HttpClient } from '@angular/common/http';
import { computed, inject, Injectable, signal } from '@angular/core';
import { Router } from '@angular/router';
import { catchError, finalize, map, Observable, of, shareReplay, switchMap, tap, throwError } from 'rxjs';
import { environment } from '../../../environments/environment';

export interface Grant {
  code: string;
  dataScope: 'Own' | 'Team' | 'All';
}
export interface Profile {
  userId: number;
  employeeId: number | null;
  email: string;
  roles: string[];
  grants: Grant[];
}
interface Session {
  accessToken: string;
  profile: Profile;
}

@Injectable()
export class AuthService {
  private readonly http = inject(HttpClient);
  private readonly router = inject(Router);
  private readonly base = environment.apiBaseUrl + '/auth/';
  private readonly session = signal<Session | null>(null);
  private pending?: Observable<Session>;
  private generation = 0;
  readonly profile = computed(() => this.session()?.profile);
  readonly token = computed(() => this.session()?.accessToken);

  canAccess(code: string, record: { employeeId: number; managerId: number | null }): boolean {
    const subject = this.profile();
    return subject?.grants.some(grant => grant.code === code &&
      (grant.dataScope === 'All' || (subject.employeeId != null && (
        (grant.dataScope === 'Own' && subject.employeeId === record.employeeId) ||
        (grant.dataScope === 'Team' && subject.employeeId === record.managerId)
      )))) ?? false;
  }

  has(code: string): boolean {
    if (code === 'Directory') {
      return this.profile()?.grants.some(g => g.code === 'Employee.Read.' + g.dataScope) ?? false;
    }
    if (code === 'Employee.Create') {
      return this.profile()?.grants.some(g => g.code === 'Employee.Write' && g.dataScope === 'All') ?? false;
    }
    return this.profile()?.grants.some(g => g.code === code &&
      (!['User.Manage', 'Role.Manage', 'Org.Read', 'Org.Manage'].includes(code) || g.dataScope === 'All')) ?? false;
  }

  login(email: string, password: string) {
    const generation = ++this.generation;
    return this.http.post<Session>(this.base + 'login', { email, password }).pipe(
      tap(session => { if (generation === this.generation) this.session.set(session); }),
    );
  }

  refresh(): Observable<Session> {
    if (!this.pending) {
      const generation = this.generation;
      const user = this.profile()?.userId;
      this.pending = this.http.post<Session>(this.base + 'refresh', {}).pipe(
        map(session => {
          if (generation !== this.generation || (user && user !== session.profile.userId)) {
            throw new Error('Session changed');
          }
          this.session.set(session);
          return session;
        }),
        catchError((error: unknown) => {
          if (generation === this.generation) this.session.set(null);
          return throwError(() => error);
        }),
        finalize(() => { this.pending = undefined; }),
        shareReplay({ bufferSize: 1, refCount: false }),
      );
    }
    return this.pending;
  }

  restore(): Observable<boolean> {
    return this.token() ? of(true) : this.refresh().pipe(map(() => true), catchError(() => of(false)));
  }

  logout() {
    const ready = this.pending?.pipe(catchError(() => of(null))) ?? of(null);
    return ready.pipe(
      switchMap(() => this.http.post<void>(this.base + 'logout', {})),
      tap(() => this.end()),
    );
  }

  end() {
    this.generation++;
    this.session.set(null);
    void this.router.navigateByUrl('/auth/login');
  }

  forgot(email: string) {
    return this.http.post<void>(this.base + 'forgot-password', { email });
  }

  reset(token: string, newPassword: string) {
    return this.http.post<void>(this.base + 'reset-password', { token, newPassword });
  }

  change(currentPassword: string, newPassword: string) {
    return this.http.post<void>(this.base + 'change-password', { currentPassword, newPassword });
  }
}
