#ifndef RISK_MANAGER_MQH
#define RISK_MANAGER_MQH

class CRiskManager
  {
public:
   bool ValidateRiskPercent(const double riskPercent) const
     {
      return (riskPercent > 0.0 && riskPercent <= 100.0);
     }

   bool IsImplemented() const
     {
      return false;
     }
  };

#endif
