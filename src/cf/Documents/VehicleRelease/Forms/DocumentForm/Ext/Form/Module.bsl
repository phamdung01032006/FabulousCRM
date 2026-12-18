&AtServer
Procedure OnCreateAtServer(Cancel, StandardProcessing)
	FillVehicleDataAtServer();
EndProcedure

&AtClient
Procedure VehicleOnChange(Item)
	FillVehicleDataAtServer();
EndProcedure

&AtServer
Procedure FillVehicleDataAtServer()
	If Not ValueIsFilled(Object.Vehicle) Then
		InfoStatus = Enums.VehicleStatus.PendingRelease;
		InfoCurrentPrice = 0;
		InfoTechnicalCleared = False;
		InfoPapersCleared = False;
		Return;
	EndIf;
	State = SalesValidationService.GetVehicleState(Object.Vehicle);
	InfoStatus = State.Status;
	InfoCurrentPrice = State.ListPrice;
	If Object.ListPrice <= 0 And State.ListPrice > 0 Then
		Object.ListPrice = State.ListPrice;
	EndIf;
	Query = New Query;
	Query.Text =
	"SELECT
	|	Vehicles.TechnicalCleared AS TechnicalCleared,
	|	Vehicles.PapersCleared AS PapersCleared
	|FROM
	|	Catalog.Vehicles AS Vehicles
	|WHERE
	|	Vehicles.Ref = &VehicleRef";
	Query.SetParameter("VehicleRef", Object.Vehicle);
	Selection = Query.Execute().Select();
	If Selection.Next() Then
		InfoTechnicalCleared = Selection.TechnicalCleared;
		InfoPapersCleared = Selection.PapersCleared;
	EndIf;
EndProcedure

&AtClient
Procedure OnOpen(Cancel)
    UpdateActionVisibility();
EndProcedure

&AtClient
Procedure ActionOnChange(Item)
    UpdateActionVisibility();
EndProcedure

&AtClient
Procedure UpdateActionVisibility()
    IsSuspend = (Object.Action = PredefinedValue("Enum.ReleaseAction.SuspendSale"));
    Items.ListPrice.Visible = Not IsSuspend;
    Items.PapersConfirmed.Visible = Not IsSuspend;
    If IsSuspend Then
        Object.ListPrice = 0;
        Object.PapersConfirmed = False;
    EndIf;
EndProcedure

