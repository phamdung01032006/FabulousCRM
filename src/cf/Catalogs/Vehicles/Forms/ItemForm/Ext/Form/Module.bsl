&AtServer
Procedure OnCreateAtServer(Cancel, StandardProcessing)
	If ValueIsFilled(Object.Ref) Then
		State = SalesValidationService.GetVehicleState(Object.Ref);
		CurrentStatus = State.Status;
		CurrentPrice = State.ListPrice;
		CurrentReleaseDate = State.ReleaseDate;
	EndIf;
	
	If Not AccessControlService.CheckVehicleEditor(False) Then
    	ReadOnly = True;
	EndIf;

EndProcedure

&AtClient
Procedure ModelOnChange(Item)
	ModelData = GetDefaultSeatCountAtServer(Object.Model);
	If ModelData.SeatCount > 0 Then
		Object.SeatCount = ModelData.SeatCount;
	EndIf;
	Object.Variant = ModelData.EmptyVariant;
EndProcedure

&AtServerNoContext
Function GetDefaultSeatCountAtServer(ModelRef)
	Result = New Structure("SeatCount, EmptyVariant", 0, Catalogs.VehicleVariants.EmptyRef());
	If Not ValueIsFilled(ModelRef) Then
		Return Result;
	EndIf;
	Query = New Query;
	Query.Text =
	"SELECT
	|	Models.DefaultSeatCount AS DefaultSeatCount
	|FROM
	|	Catalog.VehicleModels AS Models
	|WHERE
	|	Models.Ref = &ModelRef";
	Query.SetParameter("ModelRef", ModelRef);
	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Result.SeatCount = Selection.DefaultSeatCount;
	EndIf;
	Return Result;
EndFunction
