import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hasBadWord, isBadName } from '../src/words.ts'

test('stops bad words, however they are dressed up', () => {
  for (const s of ['fuck', 'FUCK this', 'f.u.c.k', 'f u c k', 'fuuuuck', 'sh*t? no, fuck1ng', 'PUT@NGINA', 'gago ka', 'motherfucker']) assert.ok(hasBadWord(s), s)
  for (const s of ['xfuckx', 'f_u_c_k', 'n1gger99', 'gago', 'clo', 'c.l.o', 'admin']) assert.ok(isBadName(s), s)
})

test('leaves ordinary captions and names alone', () => {
  for (const s of ['Nude top, thong sandals', 'Class picture day', 'My cocktail dress', 'Scunthorpe', 'Dickies pants, ₱200 sa ukay', 'Ang init! Light linen lang.', 'Grape skirt', 'I am a bakla and I love this', '']) assert.ok(!hasBadWord(s), s)
  for (const s of ['maria', 'cloe', 'chloe_99', 'juan.dc', 'grapes', 'class_of_27', 'therapist']) assert.ok(!isBadName(s), s)
})
