/// Deterministic offline planning; no climate feed, AI model, or treatment
/// advice is implied. Dates are farm-local calendar days, not device instants.
enum CalendarStatus { upcoming, today, overdue }
enum StockStatus { sufficient, low, empty }
final class FarmDay implements Comparable<FarmDay> {
  final DateTime _utc;
  FarmDay._(this._utc);
  factory FarmDay.parse(String value) {
    if(!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) throw const FormatException('Invalid farm day');
    final date=DateTime.tryParse('${value}T00:00:00Z');
    if(date==null||date.year<1900||date.year>2200||!date.toIso8601String().startsWith('${value}T'))throw const FormatException('Invalid farm day');
    return FarmDay._(date);
  }
  int daysUntil(FarmDay other)=>other._utc.difference(_utc).inDays;
  @override int compareTo(FarmDay other)=>_utc.compareTo(other._utc);
  @override String toString()=>_utc.toIso8601String().substring(0,10);
  @override bool operator==(Object other)=>other is FarmDay&&_utc==other._utc;
  @override int get hashCode=>_utc.hashCode;
}
final class CropSchedule {
  final FarmDay planting;
  final FarmDay? estimatedHarvest;
  CropSchedule(this.planting,this.estimatedHarvest){
    if(estimatedHarvest!=null&&planting.compareTo(estimatedHarvest!)>0)throw ArgumentError('Harvest before planting');
  }
  int? daysToHarvest(FarmDay reference)=>estimatedHarvest==null?null:reference.daysUntil(estimatedHarvest!);
  CalendarStatus? harvestStatus(FarmDay reference){
    final days=daysToHarvest(reference);
    return days==null?null:days<0?CalendarStatus.overdue:days==0?CalendarStatus.today:CalendarStatus.upcoming;
  }
}
StockStatus stockStatus(int balanceMilli,int thresholdMilli){
  if(balanceMilli<0||thresholdMilli<0)throw ArgumentError('Negative stock');
  return balanceMilli==0?StockStatus.empty:balanceMilli<=thresholdMilli?StockStatus.low:StockStatus.sufficient;
}
/// Only measured kilograms; other units must not be aggregated as kilograms.
double yieldKgPerHectare(int quantityMilliKg,int areaSquareMeters){
  if(quantityMilliKg<0||quantityMilliKg>1000000000000||areaSquareMeters<=0||areaSquareMeters>10000000000)throw ArgumentError('Out of range');
  return quantityMilliKg*10/areaSquareMeters;
}
/// Geometric water volume, not an irrigation recommendation. Input depth is
/// supplied by an authorized agronomist or a known plan; no weather inference.
int waterVolumeLiters(int depthMillimeters,int areaSquareMeters){
  if(depthMillimeters<0||depthMillimeters>1000||areaSquareMeters<=0||areaSquareMeters>10000000000)throw ArgumentError('Out of range');
  return depthMillimeters*areaSquareMeters;
}
