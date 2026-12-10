import 'package:agrosmart_domain/platform/capability_policy.dart';
import 'package:agrosmart_domain/planning/agricultural_planning.dart';
void main(){
  var count=0;
  void check(bool value,String label){if(!value)throw StateError(label);count++;print('PASS $label');}
  bool rejects(void Function() f){try{f();return false;}catch(_){return true;}}
  const verified=PlatformEvidence(encryptedStorage:true,keyProtection:true,sessionLifecycle:true,backupRoundtrip:true,accessibility:true,remoteIdentity:true,remoteAuthorization:true,tvNavigation:true,releaseVerified:true);
  check(AgroTarget.values.every((p)=>plannedMode(p,const PlatformEvidence())==CapabilityMode.blocked),'all unverified targets blocked');
  check(plannedMode(AgroTarget.android,const PlatformEvidence(),syntheticQa:true)==CapabilityMode.syntheticQa,'QA not release');
  check(plannedMode(AgroTarget.windows,verified)==CapabilityMode.localReadWrite,'local capability only after all evidence');
  check(plannedMode(AgroTarget.web,verified)==CapabilityMode.onlineOnly,'web no protected offline store');
  check(plannedMode(AgroTarget.tv,verified)==CapabilityMode.onlineReadOnly,'TV read only');
  check(plannedMode(AgroTarget.ios,const PlatformEvidence(encryptedStorage:true,keyProtection:true,sessionLifecycle:true,accessibility:true,releaseVerified:true))==CapabilityMode.blocked,'missing backup fails closed');
  final day=FarmDay.parse('2028-02-28'),leap=FarmDay.parse('2028-02-29'),next=FarmDay.parse('2028-03-01');
  check(day.daysUntil(next)==2&&leap.daysUntil(next)==1,'calendar leap days');
  check(rejects(()=>FarmDay.parse('2027-02-29')),'invalid date denied');
  check(rejects(()=>CropSchedule(next,day)),'harvest before planting denied');
  final schedule=CropSchedule(day,next);
  check(schedule.harvestStatus(day)==CalendarStatus.upcoming&&schedule.harvestStatus(next)==CalendarStatus.today&&schedule.harvestStatus(FarmDay.parse('2028-03-02'))==CalendarStatus.overdue,'calendar status');
  check(CropSchedule(day,null).daysToHarvest(next)==null,'unknown harvest stays unknown');
  check(stockStatus(0,10)==StockStatus.empty&&stockStatus(10,10)==StockStatus.low&&stockStatus(11,10)==StockStatus.sufficient,'stock thresholds');
  check(rejects(()=>stockStatus(-1,10)),'negative stock denied');
  check(yieldKgPerHectare(250000,5000)==500,'measured yield');
  check(waterVolumeLiters(5,200)==1000,'geometric water volume');
  check(rejects(()=>yieldKgPerHectare(10,0)),'invalid area denied');
  print('future_domain_checks=$count');
}
