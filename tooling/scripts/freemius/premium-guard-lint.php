<?php
/**
 * Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
 *
 * Source lint for negated premium guards:
 *
 *   if ( ! $fs->can_use_premium_code__premium_only() ) { upsell; return; }
 *   ...premium feature code...
 *
 * Freemius strips a positive `if ( x__premium_only() ) { ... }` block from the free build, but for
 * a negated one it drops only the condition and keeps everything after it, so the premium code
 * below ships in the free build with no marker left for the free zip scan to find (QPP 6.0.7:
 * the IPN listener, coupons, recurring and more; trialware under wp.org guideline 5).
 *
 * Put premium code inside a positive premium block or a __premium_only function or file, and
 * use the non-stripped can_use_premium_code() for an upsell condition.
 *
 * It also flags a __premium_only call inside a compound condition
 * (`if ( $a && $fs->is__premium_only() )`): Freemius strips only a condition that is the bare call,
 * so a compound one ships in the free build. Split it into a positive premium block around the
 * other test.
 *
 * A negated or compound guard inside a function whose own name ends in __premium_only is fine: Freemius
 * removes the whole function. Files with __premium_only in their path are skipped.
 *
 *   php premium-guard-lint.php <source root>
 *
 * Prints "negated-guard|compound-guard <file>:<line> <call>() in <function>" per finding; exits 1 if any.
 */

$root = rtrim( $argv[1] ?? '.', '/' );
$skip = '#/(vendor|node_modules|freemius|dist|build|zipped|tests|\.git)/#';
$found = 0;

$it = new RecursiveIteratorIterator( new RecursiveDirectoryIterator( $root, FilesystemIterator::SKIP_DOTS ) );
foreach ( $it as $file ) {
	$path = $file->getPathname();
	if ( substr( $path, -4 ) !== '.php' || preg_match( $skip, $path ) || stripos( $path, 'premium_only' ) !== false ) {
		continue;
	}
	$tokens = @token_get_all( file_get_contents( $path ) );
	$n      = count( $tokens );
	// Stack of [function name, brace depth at which its body opened].
	$fstack  = array();
	$depth   = 0;
	$pending = null; // name of a function whose body brace has not opened yet.
	// Brace depths of positive premium blocks (`if ( $fs->is__premium_only() ) {`): Freemius
	// removes them whole, so nothing inside one can reach the free build.
	$pstack     = array();
	$pending_pb = false;
	for ( $i = 0; $i < $n; $i++ ) {
		$t = $tokens[ $i ];
		if ( is_array( $t ) ) {
			if ( T_FUNCTION === $t[0] ) {
				$pending = '{closure}';
				for ( $j = $i + 1; $j < $n; $j++ ) {
					if ( is_array( $tokens[ $j ] ) && T_STRING === $tokens[ $j ][0] ) {
						$pending = $tokens[ $j ][1];
						break;
					}
					if ( '(' === $tokens[ $j ] ) {
						break;
					}
				}
			} elseif ( T_CURLY_OPEN === $t[0] || T_DOLLAR_OPEN_CURLY_BRACES === $t[0] ) {
				$depth++;
			} elseif ( T_IF === $t[0] || T_ELSEIF === $t[0] ) {
				// Read the condition up to its matching ')'.
				$j = $i + 1;
				while ( $j < $n && '(' !== $tokens[ $j ] ) {
					$j++;
				}
				$p = 0;
				$cond = array();
				for ( ; $j < $n; $j++ ) {
					$c = $tokens[ $j ];
					if ( '(' === $c ) {
						$p++;
					} elseif ( ')' === $c ) {
						$p--;
						if ( 0 === $p ) {
							break;
						}
					}
					$cond[] = $c;
				}
				// A __premium_only call in a compound condition (`$a && $fs->is__premium_only()`):
				// Freemius recognises only a condition that is the bare call, so a compound one is
				// left in the free build, calling a method the free SDK does not have.
				$cc       = count( $cond );
				$premcall = null;
				$compound = false;
				$operand  = array( T_WHITESPACE, T_VARIABLE, T_OBJECT_OPERATOR, T_DOUBLE_COLON, T_STRING, T_NS_SEPARATOR, T_CONSTANT_ENCAPSED_STRING, T_LNUMBER );
				foreach ( array( 'T_NULLSAFE_OBJECT_OPERATOR', 'T_NAME_QUALIFIED', 'T_NAME_FULLY_QUALIFIED' ) as $tn ) {
					if ( defined( $tn ) ) {
						$operand[] = constant( $tn );
					}
				}
				for ( $k = 0; $k < $cc; $k++ ) {
					$c = $cond[ $k ];
					if ( is_array( $c ) && T_STRING === $c[0] && substr( strtolower( $c[1] ), -14 ) === '__premium_only' ) {
						$premcall = $premcall ?? $c[1];
					}
					if ( '(' === $c || ')' === $c || '!' === $c || ',' === $c ) {
						continue;
					}
					if ( ! is_array( $c ) || ! in_array( $c[0], $operand, true ) ) {
						$compound = true;
					}
				}
				$negated = in_array( '!', $cond, true );
				if ( null !== $premcall && ! $compound && ! $negated ) {
					$pending_pb = true;
				}
				if ( null !== $premcall && $compound && ! $pstack ) {
					$fn = $fstack ? end( $fstack )[0] : '(file scope)';
					if ( substr( strtolower( $fn ), -14 ) !== '__premium_only' ) {
						printf( "compound-guard %s:%d %s() in %s\n", substr( $path, strlen( $root ) + 1 ), $t[2], $premcall, $fn );
						$found++;
					}
				}
				// A '!' whose operand is a call ending __premium_only.
				for ( $k = 0; $k < $cc; $k++ ) {
					if ( '!' !== $cond[ $k ] ) {
						continue;
					}
					for ( $m = $k + 1; $m < $cc; $m++ ) {
						$c = $cond[ $m ];
						if ( is_array( $c ) && T_WHITESPACE === $c[0] ) {
							continue;
						}
						if ( is_array( $c ) && T_STRING === $c[0] && substr( strtolower( $c[1] ), -14 ) === '__premium_only' ) {
							$fn = $fstack ? end( $fstack )[0] : '(file scope)';
							if ( substr( strtolower( $fn ), -14 ) !== '__premium_only' && ! $pstack ) {
								printf( "negated-guard %s:%d %s() in %s\n", substr( $path, strlen( $root ) + 1 ), $t[2], $c[1], $fn );
								$found++;
							}
							break;
						}
						// Stay within the operand: variables, ->, ::, names, '(' of a wrapping paren.
						if ( ( is_array( $c ) && in_array( $c[0], array( T_VARIABLE, T_OBJECT_OPERATOR, T_DOUBLE_COLON, T_STRING, T_NS_SEPARATOR ), true ) ) || '(' === $c ) {
							continue;
						}
						if ( defined( 'T_NULLSAFE_OBJECT_OPERATOR' ) && is_array( $c ) && T_NULLSAFE_OBJECT_OPERATOR === $c[0] ) {
							continue;
						}
						if ( defined( 'T_NAME_QUALIFIED' ) && is_array( $c ) && in_array( $c[0], array( T_NAME_QUALIFIED, T_NAME_FULLY_QUALIFIED ), true ) ) {
							continue;
						}
						break;
					}
				}
			}
			continue;
		}
		if ( '{' === $t ) {
			$depth++;
			if ( $pending_pb ) {
				$pstack[]   = $depth;
				$pending_pb = false;
			}
			if ( null !== $pending ) {
				$fstack[] = array( $pending, $depth );
				$pending  = null;
			}
		} elseif ( '}' === $t ) {
			if ( $fstack && end( $fstack )[1] === $depth ) {
				array_pop( $fstack );
			}
			if ( $pstack && end( $pstack ) === $depth ) {
				array_pop( $pstack );
			}
			$depth--;
		} elseif ( ';' === $t && null !== $pending ) {
			$pending = null; // abstract or interface method: no body.
		}
	}
}
exit( $found ? 1 : 0 );
