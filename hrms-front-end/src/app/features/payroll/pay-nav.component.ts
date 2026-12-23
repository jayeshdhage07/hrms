import { ChangeDetectionStrategy, Component, input } from '@angular/core';
@Component({
  selector:'hr-pay-nav',standalone:false,changeDetection:ChangeDetectionStrategy.OnPush,
  template:`
    <div class="heading-row"><div><p class="eyebrow">Maharashtra · INR</p><h1>{{title()}}</h1></div></div>
    <nav aria-label="Payroll">
      <a *hasPermission="'Payroll.Read'" routerLink="/payroll/runs" routerLinkActive="current">Runs</a>
      <a *hasPermission="'Payroll.Configure'" routerLink="/payroll/components" routerLinkActive="current">Components</a>
      <a *hasPermission="'Payroll.Configure'" routerLink="/payroll/structures" routerLinkActive="current">Structures</a>
      <a *hasPermission="'Salary.Manage'" routerLink="/payroll/salaries" routerLinkActive="current">Assignments</a>
      <a *hasPermission="'Tax.Read'" routerLink="/payroll/declarations" routerLinkActive="current">Declarations</a>
    </nav>`,
  styles:['nav{display:flex;gap:.5rem;flex-wrap:wrap;margin-bottom:1.25rem}a{padding:.6rem .9rem;text-decoration:none;border-radius:.6rem;color:#484568}.current{background:#e9e7ff;color:#3729aa;font-weight:600}']
})
export class PayNavComponent { readonly title=input.required<string>(); }
