# Vault First-Depositor Defense

Share issuance rounds down to a whole share unit. If the price of one share unit is high enough, a small deposit can round down to zero shares. First-depositor inflation exploits this behavior in vaults where a direct token transfer can raise the asset balance used to price shares. [Vault Share Math](01-Vault-Share-Math.md)

## Virtual offsets

`VaultDeposit` uses an ERC-4626-style virtual offset in `_issueSharesForAmount` and `_shareValue`. It adds 100,000,000 virtual share units and 1 virtual underlying unit to the calculation. These are arithmetic adjustments. They do not change balances or the actual share supply. [VaultDeposit.sol](../src/VaultDeposit.sol)

```text
accountedAssets = totalIdle + totalDebt
virtualSupply   = totalSupply + 10**8
virtualAssets   = accountedAssets + 1
```

Both conversions multiply before dividing. Solidity integer division rounds each result down. The amounts below are in the smallest units of the underlying token or of the vault shares.

```text
sharesIssued = amount * virtualSupply / virtualAssets
assetValue   = shares * virtualAssets / virtualSupply
```

## Worked examples

### First deposit into an empty vault

With zero assets and zero shares, the offsets make the calculation well-defined. A deposit of 100 underlying units mints 10 billion share units.

```text
sharesIssued = 100 * (0 + 100,000,000) / (0 + 1)
             = 10,000,000,000 share units
```

### Conversions with assets and shares already in the vault

Suppose the vault has 2 idle underlying units, 3 underlying units allocated to strategies, and 100,000,000 share units outstanding. Its virtual asset balance is 6 and its virtual share supply is 200,000,000.

```text
Shares issued for 2 underlying units
  2 * 200,000,000 / 6 = 66,666,666 share units (rounded down)

Underlying value of 70,000,000 share units
  70,000,000 * 6 / 200,000,000 = 2.1 underlying units
  _shareValue returns 2 underlying units (rounded down)
```

## How this vault handles direct transfers

`_totalAssets()` uses the vault's accounting counters, `totalIdle + totalDebt`. A direct ERC-20 transfer changes the token balance but leaves those counters untouched, so it leaves the share calculation unchanged. If a valid deposit amount still rounds to zero shares, `deposit` reverts with `Vault/zero-shares-issued` before pulling the underlying. [VaultShareMath.sol](../src/VaultShareMath.sol) · [VaultDeposit.sol](../src/VaultDeposit.sol)
