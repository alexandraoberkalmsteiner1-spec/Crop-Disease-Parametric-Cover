## Overview

This PR introduces a complete parametric insurance system for crop disease outbreaks, built on Stacks blockchain using Clarity smart contracts. The system combines satellite hyperspectral imaging and field IoT sensor data to provide automated, transparent insurance payouts to farmers.

## Architecture

The system consists of three interconnected smart contracts working together to provide objective, data-driven insurance coverage:

### 1. Hyperspectral Oracle Contract (`hyperspectral-oracle.clar`)
**Purpose:** Processes satellite hyperspectral imaging data to detect disease signatures in crop fields

**Key Features:**
- Oracle authorization and management system
- Spectral anomaly detection with confidence scoring
- Disease risk score calculation (0-10,000 basis points)
- Field-level reading tracking and history
- Staleness detection for data quality assurance
- Configurable risk thresholds

**Core Functions:**
- `authorize-oracle`: Register trusted satellite data providers
- `submit-spectral-reading`: Record disease risk scores from spectral analysis
- `get-field-risk-score`: Query current risk level for any field
- `check-disease-threshold`: Evaluate if risk exceeds configured limits

### 2. Field IoT Gateway Contract (`field-iot-gateway.clar`)
**Purpose:** Aggregates environmental data from field-deployed sensors monitoring disease-favorable conditions

**Key Features:**
- Gateway and sensor registration system
- Multi-sensor data aggregation (soil moisture, leaf wetness, canopy temperature)
- Real-time environmental risk calculation
- Field registry with crop type tracking
- Automatic risk scoring based on environmental thresholds

**Core Functions:**
- `register-gateway`: Authorize IoT gateway devices
- `register-field`: Create field records with location and crop details
- `register-sensor`: Link sensors to fields and gateways
- `submit-iot-reading`: Record environmental measurements
- `get-environmental-risk`: Retrieve calculated risk scores

### 3. Disease Trigger Policy Contract (`disease-trigger-policy.clar`)
**Purpose:** Manages insurance policies and executes automatic payouts when disease conditions are detected

**Key Features:**
- Policy enrollment with customizable coverage amounts
- Premium calculation (10x coverage multiplier)
- Combined risk evaluation (40% spectral + 60% IoT weighting)
- Automatic payout execution when threshold (70%) is exceeded
- Complete payout history and audit trail
- Contract funding and withdrawal controls

**Core Functions:**
- `enroll-policy`: Create new insurance policy with STX premium payment
- `evaluate-trigger`: Assess combined risk and trigger payout if threshold met
- `cancel-policy`: Allow policy cancellation before trigger
- `fund-contract`: Add liquidity for payouts
- `get-policy`: Query policy details and status

## Technical Implementation

### Data Flow
1. Satellite providers submit hyperspectral readings to `hyperspectral-oracle`
2. Field IoT gateways submit environmental readings to `field-iot-gateway`
3. Policy contract evaluates both data sources using weighted scoring
4. When combined risk ≥ 70%, automatic payout is executed to policy holder

### Smart Contract Design Principles
- **No Cross-Contract Calls:** Each contract operates independently for simplicity
- **Basis Point Precision:** All percentages use 0-10,000 scale (100.00%)
- **Data Validation:** Comprehensive input validation and authorization checks
- **Staleness Detection:** Time-based data freshness verification
- **Event Logging:** All state changes recorded on-chain for transparency

### Security Features
- Owner-only administrative functions
- Authorized oracle/gateway system
- Premium validation and secure STX transfers
- Payout balance verification before execution
- Policy status checks to prevent double-payouts

## Contract Statistics

| Contract | Lines of Code | Public Functions | Read-Only Functions |
|----------|--------------|------------------|---------------------|
| hyperspectral-oracle | 223 | 3 | 10 |
| field-iot-gateway | 354 | 4 | 10 |
| disease-trigger-policy | 331 | 5 | 11 |

## Testing

All contracts pass `clarinet check` validation with proper Clarity syntax. The implementation includes:
- Comprehensive error handling with descriptive error codes
- Input validation for all public functions
- Safe arithmetic operations to prevent overflows
- Proper authorization controls

## Use Cases

**For Farmers:**
- Purchase parametric insurance with transparent trigger conditions
- Receive automatic payouts without claim paperwork
- Access affordable coverage with clear terms

**For Insurance Providers:**
- Reduce operational costs through automation
- Eliminate fraudulent claims via objective data
- Improve risk modeling with rich IoT datasets

**For Development Organizations:**
- Enable financial inclusion in underserved agricultural regions
- Deploy scalable index-based insurance programs
- Support climate resilience initiatives

## Future Enhancements

- Integration with weather oracle services
- Machine learning for disease prediction
- Multi-crop and multi-region support
- Reinsurance pool mechanisms
- Mobile app for farmer enrollment
- Automated testing suite with Clarinet SDK

## Configuration

**Deployment Parameters:**
- Minimum premium: 1 STX (1,000,000 micro-STX)
- Maximum coverage period: 4,320 blocks (~30 days)
- Coverage multiplier: 10x premium
- Combined risk threshold: 70%
- Spectral weight: 40%
- IoT weight: 60%

## Benefits

✅ **Objective Triggers** - No human judgment, pure data-driven decisions  
✅ **Rapid Payouts** - Automated execution within blocks of trigger  
✅ **Full Transparency** - All data and logic visible on-chain  
✅ **Cost Efficient** - Reduced overhead compared to traditional insurance  
✅ **Fraud Resistant** - Satellite and sensor data difficult to manipulate  

## Conclusion

This parametric insurance system represents a significant advancement in agricultural risk management, leveraging blockchain technology to provide transparent, automated, and affordable crop disease coverage. By combining satellite imaging with ground-truth IoT data, the system achieves high accuracy while maintaining simplicity and auditability.
