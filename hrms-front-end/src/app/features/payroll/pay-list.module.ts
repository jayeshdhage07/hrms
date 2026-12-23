import { ChangeDetectionStrategy, Component, input, NgModule } from '@angular/core';
import { Listing } from '../../shared/listing';
import { SharedModule } from '../../shared/shared.module';

@Component({
  selector:'hr-pay-list', standalone:false, changeDetection:ChangeDetectionStrategy.OnPush,
  template:`
    @let l = list();
    <form class="tools" (submit)="$event.preventDefault(); l.search = term.value; l.load()">
      <input type="search" #term maxlength="100" [placeholder]="label()" [attr.aria-label]="label()">
      <button matButton="outlined">Search</button>
    </form>
    <hr-status [operation]="l.op"/>
    @if(!l.op.busy() && !l.op.error()){
      @if(l.total()===0){<p role="status">No records found.</p>}
      <div class="scroll"><ng-content/></div>
      <div class="actions">
        <span>{{l.total()}} records · Page {{l.page()}}</span>
        <button matButton [disabled]="l.page()===1" (click)="l.load(l.page()-1)">Previous</button>
        <button matButton [disabled]="l.page()*l.size>=l.total()" (click)="l.load(l.page()+1)">Next</button>
      </div>
    }`
})
export class PayListComponent<T> {
  readonly list = input.required<Listing<T>>();
  readonly label = input('Employee code');
}
@NgModule({imports:[SharedModule],declarations:[PayListComponent],exports:[PayListComponent]})
export class PayListModule {}
