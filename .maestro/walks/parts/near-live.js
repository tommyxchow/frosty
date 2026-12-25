// Checks that the video is about as close to live as before a pause. BEFORE and
// NOW are what the controls say, with a number of seconds in it.
function seconds(text) {
  var number = /[\d.]+/.exec(text);
  if (!number) throw new Error('There is no delay in: ' + text);
  return Number(number[0]);
}
if (seconds(NOW) > seconds(BEFORE) + 8) throw new Error('From ' + BEFORE + ' it went to ' + NOW);
