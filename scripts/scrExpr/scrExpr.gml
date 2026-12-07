enum ExprSymbolTypes {
	NUMBER,
	STRING,
	FUNCTION
}

function ExprSymbol(_name="zero", _typ=ExprSymbolTypes.NUMBER, _val=0, _temp=1) constructor {
	name = _name;
	symType = _typ;
	/// @type {Any}
	value = undefined;
	tempVar = _temp;

	/// @type {Function} A getter that can be overrided.
	getter = function() {
		return value;
	}

	/// @type {Function} A setter that can be overrided.
	setter = function(val) {
		value = val;
	}
	
	static get_type = function () {
		return symType;
	}
	static get_value = function () {
		if(getter == undefined) {
			throw $"Symbol {name} is writeonly.";
		}
		var _result = getter();
		if(symType == ExprSymbolTypes.NUMBER)
			return expr_require_finite(_result, name);
		return _result;
	}
	static set_value = function (_val, _init = false) {
		if(setter == undefined) {
			throw $"Symbol {name} is readonly, which cannot be set to {_val}.";
		}

		if(tempVar && !_init)
			throw $"You cannot assign a tempvar {value} with a value {_val}.";
		
		if(is_struct(_val) && !is_method(_val))
			_val = _val.get_value();
		
		// Value type check
		
		if(symType == ExprSymbolTypes.NUMBER) {
			if(is_string(_val) || is_int32(_val) || is_int64(_val) || is_bool(_val))
				_val = real(_val);
			_val = expr_require_finite(_val, name);
		}
		if(symType == ExprSymbolTypes.FUNCTION && !is_method(_val))
			throw $"Symbol {name} is a method, which cannot be set to {_val}";
		if(symType == ExprSymbolTypes.STRING && !is_string(_val))
			throw $"Symbol {name} is a string, which cannot be set to {_val}";
		
		if(setter != undefined) {
			setter(_val);
		}
	}
	
	static toString = function () {
		return string(get_value());
	}

	static set_setter = function(setter) {
		self.setter = setter;
		return self;
	}

	static set_getter = function(getter) {
		self.getter = getter;
		return self;
	}
	
	set_value(_val, true);
}

/// @description Reject invalid numeric results before they can reach a chart property.
function expr_require_finite(_value, _label) {
	if(is_undefined(_value))
		throw $"Variable {_label} was not defined before reading.";
	if(!is_real(_value) || is_nan(_value) || is_infinity(_value))
		throw $"Expression error: {_label} must be a finite number.";
	return _value;
}

function expr_init() {
	if(variable_global_exists("__expr_symbols"))
		delete global.__expr_symbols;
	global.__expr_symbols = {};
	expr_set_func("pow", 2, function(_a, _b) { return power(_a, _b); });
	expr_set_func("sin", 1, function(_a) { return sin(_a); });
	expr_set_func("cos", 1, function(_a) { return cos(_a); });
	expr_set_func("step", 2, function(_edge, _x) { return real(_x >= _edge); });
	expr_set_func("clamp", 3, function(_x, _mn, _mx) { return clamp(_x, _mn, _mx); });
	expr_set_func("exp", 1, function(_x) { return exp(_x); });
	expr_set_func("floor", 1, function(_x) { return floor(_x); });
	expr_set_func("ceil", 1, function(_x) { return ceil(_x); });
	expr_set_func("round", 1, function(_x) { return round(_x); });
	expr_set_func("rand", 1, function(_x) { return random(_x); });
	expr_set_func("randr", 2, function(_l, _r) { return random_range(_l, _r); });
	expr_set_func("irand", 1, function(_x) { return irandom(_x); });
	expr_set_func("irandr", 2, function(_l, _r) { return irandom_range(_l, _r); });
	expr_set_func("btt", 1, function(_bar) {
		if(dyc_get_timingpoints_count() == 0) {
			throw "Timing information is not set correctly. btt cannot be used."
		}

		return bar_to_time_dyn(_bar);
	});
	expr_set_func("ttb", 1, function(_time) {
		if(dyc_get_timingpoints_count() == 0) {
			throw "Timing information is not set correctly. ttb cannot be used."
		}

		return time_to_bar_dyn(_time);
	});
	expr_set_func("tabd", 2, function(_time, _deltaBars) {
		if(dyc_get_timingpoints_count() == 0) {
			throw "Timing information is not set correctly. tabd cannot be used."
		}

		return time_add_bar_delta_dyn(_time, _deltaBars);
	});

	expr_set_var("pi", 3.14159265358979323846).set_setter(undefined);
}

function expr_set_var(name, val) {
	var symbol = new ExprSymbol(name, ExprSymbolTypes.NUMBER, val, 0)
	variable_struct_set(global.__expr_symbols, name, symbol);
	return symbol;
}

function expr_set_func(name, _arity, fn) {
	var symbol = new ExprSymbol(name, ExprSymbolTypes.FUNCTION, fn, 0);
	symbol.arity = _arity;
	variable_struct_set(global.__expr_symbols, name, symbol);
	return symbol;
}

/// @returns {Any} The value of the variable.
function expr_get_var(name) {
	if(!variable_struct_exists(global.__expr_symbols, name))
		throw $"Variable {name} was not defined.";
	return global.__expr_symbols[$ name].get_value();
}

/// @returns {Struct.ExprSymbol} The symbol of the variable.
function expr_get_sym(name, init_not_existed = false) {
	if(!variable_struct_exists(global.__expr_symbols, name)) {
		if(!init_not_existed)
			throw $"Variable {name} was not defined before reading.";
		var _symbol = expr_set_var(name, 0);
		_symbol.value = undefined;
	}
		
	return global.__expr_symbols[$ name];
}

function expr_split_args(_args_text) {
	var _args = [];
	var _depth = 0;
	var _seg_start = 1;
	var _len = string_length(_args_text);
	for(var _i = 1; _i <= _len; _i++) {
		var _ch = string_char_at(_args_text, _i);
		if(_ch == "(") _depth++;
		else if(_ch == ")") _depth--;
		else if(_ch == "," && _depth == 0) {
			array_push(_args, string_trim(string_copy(_args_text, _seg_start, _i - _seg_start)));
			_seg_start = _i + 1;
		}
	}
	array_push(_args, string_trim(string_copy(_args_text, _seg_start, _len - _seg_start + 1)));
	if(array_length(_args) == 1 && _args[0] == "")
		return [];
	return _args;
}

function expr_call_func(_name, _args_text) {
	var _fn_sym = expr_get_sym(_name, false);
	if(_fn_sym.symType != ExprSymbolTypes.FUNCTION)
		throw $"Expression error: {_name} is not a function.";
	
	var _arg_exprs = expr_split_args(_args_text);
	var _count = array_length(_arg_exprs);
	if(_count != _fn_sym.arity)
		throw $"Expression error: {_name} expects {_fn_sym.arity} argument(s), got {_count}.";

	var _args = [];
	for(var _i = 0; _i < _count; _i++) {
		var _arg_res = expr_eval(_arg_exprs[_i]);
		array_push(_args, is_struct(_arg_res) ? _arg_res.get_value() : _arg_res);
	}
	
	var _fn = _fn_sym.get_value();
	var _ret = 0;
	switch(_count) {
		case 1: _ret = _fn(_args[0]); break;
		case 2: _ret = _fn(_args[0], _args[1]); break;
		case 3: _ret = _fn(_args[0], _args[1], _args[2]); break;
	}
	return new ExprSymbol(_name, ExprSymbolTypes.NUMBER, _ret);
}

function expr_cac(_opt, _a, _b = undefined) {
	if(_opt == "=") {
		if(_a.symType != ExprSymbolTypes.NUMBER)
			throw "Expression error: assignment requires a numeric variable.";
		var _assigned = _b.get_value();
		_a.set_value(_assigned);
		// Read back any setter normalization, or use the input for a write-only symbol.
		var _assigned_value = is_undefined(_a.getter) ? _assigned : _a.get_value();
		return new ExprSymbol("assignment result", ExprSymbolTypes.NUMBER, _assigned_value);
	}

	if(_a.symType == ExprSymbolTypes.FUNCTION || (!is_undefined(_b) && _b.symType == ExprSymbolTypes.FUNCTION))
		throw $"Expression error: operator {_opt} requires numbers.";

	var _va = _a.get_value();
	var _vb = is_undefined(_b) ? 0 : _b.get_value();
	var _res = 0;
	switch(_opt) {
		case "+":
			_res = _va + _vb;
			break;
		case "-":
			_res = _va - _vb;
			break;
		case "`+":
			_res = _va;
			break;
		case "`-":
			_res = -_va;
			break;
		case "*":
			_res = _va * _vb;
			break;
		case "/":
			if(sign(_vb) == 0) throw "Expression error: division by zero.";
			_res = _va / _vb;
			break;
		case "<<":
			_res = _va << _vb;
			break;
		case ">>":
			_res = _va >> _vb;
			break;
		case "%":
			if(sign(_vb) == 0) throw "Expression error: modulo by zero.";
			_res = _va % _vb;
			break;
		case "!":
			_res = sign(_va) == 0;
			break;
		case ">":
			_res = _va > _vb;
			break;
		case ">=":
			_res = _va >= _vb;
			break;
		case "<":
			_res = _va < _vb;
			break;
		case "<=":
			_res = _va <= _vb;
			break;
		case "==":
			_res = _va == _vb;
			break;
		case "!=":
			_res = _va != _vb;
			break;
		case "&":
			_res = _va & _vb;
			break;
		case "|":
			_res = _va | _vb;
			break;
		case "^":
			_res = _va ^ _vb;
			break;
		case "&&":
			_res = sign(_va) != 0 && sign(_vb) != 0;
			break;
		case "||":
			_res = sign(_va) != 0 || sign(_vb) != 0;
			break;
	}
	return new ExprSymbol("result of " + _opt, ExprSymbolTypes.NUMBER, _res);
}

global.__expr_prio = {};
///									precedence, associativity, 	unary(1) & both(2)
global.__expr_prio[$ "!"] 	= 		[2, 		1, 				1];
global.__expr_prio[$ "*"] 	= 		[3, 		0, 				0];
global.__expr_prio[$ "/"] 	= 		[3, 		0, 				0];
global.__expr_prio[$ "%"] 	= 		[3, 		0, 				0];
global.__expr_prio[$ "+"] 	= 		[4, 		0, 				2];
global.__expr_prio[$ "-"] 	= 		[4, 		0, 				2];
global.__expr_prio[$ "`+"] 	= 		[2, 		1, 				1];
global.__expr_prio[$ "`-"] 	= 		[2, 		1, 				1];
global.__expr_prio[$ "<<"] 	= 		[5, 		0, 				0];
global.__expr_prio[$ ">>"] 	= 		[5, 		0, 				0];
global.__expr_prio[$ ">" ] 	= 		[6, 		0, 				0];
global.__expr_prio[$ ">="] 	= 		[6, 		0, 				0];
global.__expr_prio[$ "<" ] 	= 		[6, 		0, 				0];
global.__expr_prio[$ "<=" ] =		[6, 		0, 				0];
global.__expr_prio[$ "==" ] =		[7, 		0, 				0];
global.__expr_prio[$ "!=" ] =		[7, 		0, 				0];
global.__expr_prio[$ "&"] 	= 		[8, 		0, 				0];
global.__expr_prio[$ "^"] 	= 		[9, 		0, 				0];
global.__expr_prio[$ "|"] 	= 		[10, 		0, 				0];
global.__expr_prio[$ "&&"] 	= 		[11, 		0, 				0];
global.__expr_prio[$ "||"] 	= 		[12, 		0, 				0];
global.__expr_prio[$ "="] 	= 		[13, 		1, 				0];

/// @description Apply the next pending unary or binary operator.
function expr_reduce(_operators, _operands) {
	var _op = array_pop(_operators);
	var _right = array_pop(_operands);
	if(global.__expr_prio[$ _op][2] == 1) {
		array_push(_operands, expr_cac(_op, _right));
	} else {
		var _left = array_pop(_operands);
		array_push(_operands, expr_cac(_op, _left, _right));
	}
}

/// @description Recognize the whitespace accepted between expression tokens.
function expr_is_space(_ch) {
	return _ch == " " || _ch == "\t" || _ch == "\r" || _ch == "\n";
}

/// @description Evaluate an expression with the native DyNode operators and symbols.
/// @returns {Struct.ExprSymbol}
function expr_eval(_expr) {
	var _prio = global.__expr_prio;
	var _operands = [];
	var _operators = [];
	var _expect_operand = true;
	var _len = string_length(_expr);

	for(var _i = 1; _i <= _len; _i++) {
		var _ch = string_char_at(_expr, _i);
		if(expr_is_space(_ch)) continue;
		if(is_alpha(_ch) || _ch == "_") {
			if(!_expect_operand) throw "Expression error: expected an operator.";
			var _j = _i + 1;
			_ch = string_char_at(_expr, _j);
			while(is_alpha(_ch) || _ch == "_" || is_number(_ch) || _ch == ".") {
				_j++;
				_ch = string_char_at(_expr, _j);
			}
			var _name = string_copy(_expr, _i, _j - _i);
			var _k = _j;
			while(expr_is_space(string_char_at(_expr, _k))) _k++;
			if(string_char_at(_expr, _k) == "(") {
				var _end = expr_find_closing_paren(_expr, _k, _len);
				var _args = string_copy(_expr, _k + 1, _end - _k - 1);
				array_push(_operands, expr_call_func(_name, _args));
				_i = _end;
			} else {
				array_push(_operands, expr_get_sym(_name, true));
				_i = _j - 1;
			}
			_expect_operand = false;
		} else if(is_number(_ch) || _ch == ".") {
			if(!_expect_operand) throw "Expression error: expected an operator.";
			var _end = expr_find_number_end(_expr, _i);
			var _literal = string_copy(_expr, _i, _end - _i);
			array_push(_operands, new ExprSymbol(_literal, ExprSymbolTypes.NUMBER, _literal));
			_i = _end - 1;
			_expect_operand = false;
		} else if(_ch == "(") {
			if(!_expect_operand) throw "Expression error: expected an operator before the opening parenthesis.";
			var _end = expr_find_closing_paren(_expr, _i, _len);
			array_push(_operands, expr_eval(string_copy(_expr, _i + 1, _end - _i - 1)));
			_i = _end;
			_expect_operand = false;
		} else {
			var _op = _ch;
			var _pair = _op + string_char_at(_expr, _i + 1);
			if(string_length(_pair) == 2 && variable_struct_exists(_prio, _pair)) {
				_op = _pair;
				_i++;
			}
			if(!variable_struct_exists(_prio, _op))
				throw $"Expression error: unknown operator {_op}.";

			var _kind = _prio[$ _op][2];
			if(_expect_operand) {
				if(_kind == 2) _op = "`" + _op;
				else if(_kind != 1) throw $"Expression error: expected an operand before {_op}.";
			} else if(_kind == 1) {
				throw $"Expression error: expected a binary operator before {_op}.";
			}

			var _current = _prio[$ _op];
			while(array_length(_operators) > 0) {
				var _previous = _prio[$ array_top(_operators)][0];
				if(_current[0] < _previous || (_current[0] == _previous && _current[1])) break;
				expr_reduce(_operators, _operands);
			}

			array_push(_operators, _op);
			_expect_operand = true;
		}
	}

	if(_expect_operand) throw "Expression error: expected an operand.";
	while(array_length(_operators) > 0) expr_reduce(_operators, _operands);
	return _operands[0];
}

/// @description Find the matching closing parenthesis for a group or function call.
function expr_find_closing_paren(_expr, _start, _length) {
	var _depth = 1;
	for(var _i = _start + 1; _i <= _length; _i++) {
		var _ch = string_char_at(_expr, _i);
		if(_ch == "(") _depth++;
		else if(_ch == ")") _depth--;
		if(_depth == 0) return _i;
	}
	throw "Expression error: missing closing parenthesis.";
}

/// @description Scan a decimal literal with an optional scientific exponent.
function expr_find_number_end(_expr, _start) {
	var _i = _start;
	while(is_number(string_char_at(_expr, _i))) _i++;
	var _digits = _i - _start;
	if(string_char_at(_expr, _i) == ".") {
		_i++;
		var _fraction_start = _i;
		while(is_number(string_char_at(_expr, _i))) _i++;
		_digits += _i - _fraction_start;
	}
	if(_digits == 0) throw "Expression error: invalid number.";

	if(string_lower(string_char_at(_expr, _i)) == "e") {
		_i++;
		var _sign = string_char_at(_expr, _i);
		if(_sign == "+" || _sign == "-") _i++;
		var _exponent_start = _i;
		while(is_number(string_char_at(_expr, _i))) _i++;
		if(_i == _exponent_start) throw "Expression error: expected exponent digits.";
	}

	var _next = string_char_at(_expr, _i);
	if(is_alpha(_next) || _next == "_" || _next == ".")
		throw "Expression error: invalid number.";
	return _i;
}

/// @description Split an expression sequence into non-empty statements.
function expr_statements(_sequence) {
	var _statements = [];
	var _parts = string_split(_sequence, ";");
	for(var _i = 0; _i < array_length(_parts); _i++) {
		var _statement = string_trim(_parts[_i]);
		if(_statement != "") array_push(_statements, _statement);
	}
	if(array_length(_statements) == 0) throw "Expression cannot be empty.";
	return _statements;
}

/// @description Execute an expression sequence for one note.
function expr_exec(_statements) {
	for(var _i = 0; _i < array_length(_statements); _i++) {
		var _statement = _statements[_i];
		try {
			var _result = expr_eval(_statement);
			// A bare symbol still reads the variable, even when its value is discarded.
			_result.get_value();
		} catch (_error) {
			throw $"'{_statement}': {string(_error)}";
		}
	}
}

function is_alpha(ch) {
	ch=string_lower(ch);
	return in_between(ord(ch), ord("a"), ord("z"))
}

function is_number(ch) {
	return in_between(ord(ch), ord("0"), ord("9"))
}