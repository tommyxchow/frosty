// Checks that the video is about as close to live as before a pause. BEFORE and
// NOW are what the controls say, with a number like 4s in it.
function seconds(text) {
  var number = /(\d+)s\b/.exec(text);
  if (!number) throw new Error('There is no delay in: ' + text);
  return Number(number[1]);
}
if (seconds(NOW) > seconds(BEFORE) + 6) throw new Error('From ' + BEFORE + ' it went to ' + NOW);
