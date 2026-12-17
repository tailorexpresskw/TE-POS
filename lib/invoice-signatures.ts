import {check,integer} from './domain.ts';

export function validateSignature(input: unknown) {
  check(Array.isArray(input) && input.length > 0 && input.length <= 128,'Draw the customer signature.');
  let points = 0;
  let hasInk = false;
  for (const stroke of input) {
    check(Array.isArray(stroke) && stroke.length > 0,'Invalid signature stroke.');
    points += stroke.length;
    check(points <= 2400,'The signature has too many points. Clear and sign again.');
    let previous: number[] | undefined;
    for (const point of stroke) {
      check(Array.isArray(point) && point.length === 2,'Invalid signature point.');
      const x = integer(point[0],'Signature x coordinate',0,1000);
      const y = integer(point[1],'Signature y coordinate',0,400);
      hasInk ||= previous !== undefined && (previous[0] !== x || previous[1] !== y);
      previous = [x,y];
    }
  }
  check(hasInk,'Draw the customer signature.');
  return input as number[][][];
}
