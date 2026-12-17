const labels = {
  garmentLength: ['Garment length', 'طول القطعة'],
  frontLength: ['Front length', 'الطول الأمامي'],
  backLength: ['Back length', 'الطول الخلفي'],
  shoulder: ['Shoulder width', 'عرض الكتفين'],
  chest: ['Chest', 'الصدر'],
  bust: ['Bust', 'محيط الصدر'],
  bustPoint: ['Shoulder to bust point', 'من الكتف إلى نقطة الصدر'],
  bustSpacing: ['Bust point spacing', 'المسافة بين نقطتي الصدر'],
  underbust: ['Underbust', 'تحت الصدر'],
  waist: ['Waist', 'الخصر'],
  hip: ['Hip', 'الأرداف'],
  shoulderToWaist: ['Shoulder to waist', 'من الكتف إلى الخصر'],
  armhole: ['Armhole', 'حفرة الإبط'],
  upperArm: ['Upper arm', 'محيط أعلى الذراع'],
  sleeveLength: ['Sleeve length', 'طول الكم'],
  elbow: ['Elbow', 'المرفق'],
  wrist: ['Wrist / cuff opening', 'المعصم / فتحة الكفة'],
  neck: ['Neck', 'الرقبة'],
  frontNeckDepth: ['Front neckline depth', 'عمق فتحة الرقبة الأمامية'],
  backNeckDepth: ['Back neckline depth', 'عمق فتحة الرقبة الخلفية'],
  hemWidth: ['Hem width', 'عرض الذيل'],
  garmentWidth: ['Garment width', 'عرض القطعة'],
  sleeveOpening: ['Sleeve opening', 'فتحة الكم'],
  outseam: ['Outseam', 'طول الساق الخارجي'],
  inseam: ['Inseam', 'طول الساق الداخلي'],
  frontRise: ['Front rise', 'ارتفاع الحجر الأمامي'],
  backRise: ['Back rise', 'ارتفاع الحجر الخلفي'],
  thigh: ['Thigh', 'محيط الفخذ'],
  knee: ['Knee', 'محيط الركبة'],
  legOpening: ['Leg opening', 'فتحة الساق'],
  slitLength: ['Slit length', 'طول الشق'],
  trainLength: ['Train length', 'طول الذيل الممتد'],
  torsoLength: ['Torso length', 'طول الجذع'],
  topLength: ['Top length', 'طول القطعة العلوية'],
  bottomWaist: ['Bottoms waist', 'خصر القطعة السفلية'],
  bottomHip: ['Bottoms hip', 'أرداف القطعة السفلية'],
} as const;

type Field = keyof typeof labels;
const sleeves = ['armhole', 'upperArm', 'sleeveLength', 'elbow', 'wrist'] as const;
const bodice = ['shoulder', 'bust', 'waist', 'hip', 'shoulderToWaist'] as const;
const neckline = ['frontNeckDepth', 'backNeckDepth'] as const;
const pantLeg = ['outseam', 'inseam', 'frontRise', 'backRise', 'thigh', 'knee', 'legOpening'] as const;
const set: readonly Field[] = [
  'topLength', 'shoulder', 'neck', 'chest', 'waist', ...sleeves,
  'bottomWaist', 'bottomHip', ...pantLeg,
];
const general: readonly Field[] = [
  'garmentLength', 'shoulder', 'chest', 'waist', 'hip', 'neck', ...sleeves,
  'hemWidth', 'outseam', 'inseam',
];

// These IDs are the stable product IDs in catalogue.json.
const templates: Record<string, {nameAr: string; fields: readonly Field[]}> = {
  '1335': {nameAr:'تفصيل بنطلون', fields:['waist','hip',...pantLeg]},
  '1336': {nameAr:'تفصيل بلوزة', fields:['garmentLength',...bodice,'bustPoint','bustSpacing','underbust',...neckline,...sleeves,'hemWidth']},
  '1337': {nameAr:'تفصيل قميص', fields:['frontLength','backLength','shoulder','chest','waist','hip','neck',...sleeves,'hemWidth']},
  '1338': {nameAr:'تفصيل فستان', fields:['garmentLength',...bodice,'bustPoint','bustSpacing','underbust',...neckline,...sleeves,'hemWidth','slitLength']},
  '1339': {nameAr:'تفصيل جاكيت', fields:['garmentLength','shoulder','chest','waist','hip','backLength','neck',...sleeves,'hemWidth']},
  '1340': {nameAr:'تفصيل فستان سهرة', fields:['garmentLength',...bodice,'bustPoint','bustSpacing','underbust',...neckline,...sleeves,'hemWidth','slitLength','trainLength']},
  '1341': {nameAr:'تفصيل تنورة', fields:['garmentLength','waist','hip','hemWidth','slitLength']},
  '1342': {nameAr:'تفصيل بشت', fields:['garmentLength','garmentWidth','shoulder','neck','sleeveLength','sleeveOpening','hemWidth']},
  '1343': {nameAr:'تفصيل زي موحّد', fields:set},
  '1344': {nameAr:'تفصيل زي طبي', fields:set},
  '1345': {nameAr:'تفصيل صديري', fields:['frontLength','backLength','shoulder','chest','waist','hip','armhole','frontNeckDepth','hemWidth']},
  '1346': {nameAr:'تفصيل جمبسوت', fields:['garmentLength',...bodice,'torsoLength',...neckline,...sleeves,...pantLeg]},
  '1347': {nameAr:'تفصيل دراعة', fields:['frontLength','backLength',...bodice,...neckline,...sleeves,'hemWidth']},
  '1348': {nameAr:'تفصيل شورت', fields:['waist','hip','outseam','inseam','frontRise','backRise','thigh','legOpening']},
  '1349': {nameAr:'تفصيل بدلة رياضية', fields:set},
  '1350': {nameAr:'تفصيل أخرى', fields:general},
  '25524': {nameAr:'تفصيل طقم أطفال', fields:set},
};

export function withTailoringMeasurements<T extends {id:string;category:string;measurementFields?:unknown}>(product: T) {
  if (product.category !== 'Tailoring' || Array.isArray(product.measurementFields)) return product;
  const template = templates[product.id];
  return {
    ...product,
    ...(template ? {nameAr:template.nameAr} : {}),
    measurementFields: (template?.fields ?? general).map(id => {
      const [label,labelAr] = labels[id];
      return {id,label,labelAr};
    }),
  };
}
