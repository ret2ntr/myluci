'use strict';
import { C, act, label } from './console.uc';

export function button(parent,ctx,x,y,w,h,title,tap,accent) {
	return act(parent,ctx,x,y,w,h,title,tap,accent?'primary':'soft');
};
export function line(parent,x,y,w,title) {
	return label(parent,x,y,w,22,title,15,C.ink);
};
